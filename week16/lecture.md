# Week 16 lecture — F4: proving the database layer

Week 15 gave the application two restricted MySQL accounts. Week 16 asks the
harder question: *what does the database actually guarantee, and what does it
only appear to guarantee?*

The answer is not "the app works". It is a set of named cases, each run against
the real schema with the real accounts, with output you can check by hand. This
lecture walks through the layers in the order the data meets them:

```
HTTP request -> service -> Hibernate/JDBC -> transaction -> MySQL
                                                   |             |
                                            constraint /    EXPLAIN +
                                            rollback        privileges
```

The application under test is WEBDEV2 branch `week16`. Nothing was copied into
this folder: the schema is `docs/week13/schema.sql`, the view is
`docs/week13/view.sql`, and the accounts are created by the Week 16 test
database script. The checks run on the disposable `webdev2_week16_test`, and a
read-only cross-check runs on the real `infoman1_week8` with `hr_app` /
`hr_report`.

---

## 1. The domain and the one invariant

```
department 1 ---- * employee 1 ---- * salary_changes
```

`employee.salary` is a **cached total**. The ledger `salary_changes` is the
source of truth: every hire, raise, bonus, deduction or adjustment is a row.
The invariant is:

```
employee.salary = SUM(salary_changes.amount_change)   for every employee
```

The view `v_employee_salary` joins the three tables, groups by employee and
exposes the difference as `drift`:

```sql
ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
```

`drift = 0.00` means the cache and the ledger agree. Every case in this week
either keeps that true or breaks it in a controlled, rolled-back way.

Why keep a cached total at all? Reading one `employee` row is cheap; summing a
ledger on every list page is not. The price is that two writes must be atomic:
move `employee.salary`, append the ledger row, commit together. Week 14 built
that; Week 16 proves it at the database boundary, not just in the service.

---

## 2. Constraints: which layer refuses what

A common junior assumption is "the database protects everything". It does not.
Each rule lives somewhere specific:

| Rule | Enforced by | Error seen in `01-runtime-cases.txt` |
| --- | --- | --- |
| `salary` cannot be missing | `NOT NULL` | `ERROR 1364 Field 'salary' doesn't have a default value` |
| `status` must be one of three values | `CHECK chk_employee_status` | `ERROR 3819 Check constraint ... is violated` |
| `reason` must be one of five values | `CHECK chk_salary_changes_reason` | `ERROR 3819 ...` |
| `emp_code` is unique | `UNIQUE uk_employee_emp_code` | `ERROR 1062 Duplicate entry 'E1001'` |
| `department_id` must exist | `FOREIGN KEY fk_employee_department` | `ERROR 1452 Cannot add or update a child row` |
| An employee with ledger rows cannot be deleted | `FOREIGN KEY fk_salary_changes_employee` | `ERROR 1451 Cannot delete or update a parent row` |
| Salary must not go below zero; a change of zero is meaningless; a deduction that would cross zero is refused | **the service only** | no SQL error — it never reaches SQL |

The last row is the important one. The schema allows a negative
`amount_change`: a deduction is a legitimate ledger row. It also allows a
direct insert that does not update `employee.salary`, which creates drift. The
database does not have a trigger keeping the two in sync, and Week 16 does not
add one. The application's service layer is the guard, and the view's `drift`
column is the detector.

Case C10b demonstrates this honestly:

```sql
START TRANSACTION;
INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (2, -100.00, 'DEDUCTION', NOW(6));

-- inside the transaction: 6800.00 | 6700.00 | drift 100.00
ROLLBACK;
-- after rollback:          6800.00 | 6800.00 | drift 0.00
```

MySQL accepted the row. Only `ROLLBACK` kept the invariant. That is not a bug
in the database; it is a design boundary you must know when you write a
migration, a report, or a repair script. A direct repair must update both the
ledger and the cached total, then check `drift`.

The foreign key is the floor under the service's "has salary history" rule. The
service returns a friendly `409` before SQL; if anything bypasses the service,
the FK still refuses to orphan the ledger (`ERROR 1451`). Two layers, two
messages, one protected invariant.

---

## 3. The transaction boundary, proved after the first write

The Week 16 requirement is precise: prove a rollback **after** the first write,
not before it. A failure before any insert proves nothing.

`salary_changes` has a test-only trigger, installed only in the disposable
database:

```sql
CREATE TRIGGER trg_week16_fail_hire
BEFORE INSERT ON salary_changes
FOR EACH ROW
BEGIN
  DECLARE visible_rows INT;
  DECLARE failure_message VARCHAR(255);
  IF NEW.amount_change = 999999.99 THEN
    SELECT COUNT(*) INTO visible_rows FROM employee WHERE salary = 999999.99;
    SET failure_message = CONCAT(
      'week16 forced failure after employee insert; employee_rows=', visible_rows);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = failure_message;
  END IF;
END
```

The scenario:

```sql
START TRANSACTION;

INSERT INTO employee (... salary = 999999.99 ...);   -- first write succeeds
-- trigger runs on the next statement:
INSERT INTO salary_changes (... amount_change = 999999.99 ...);
-- ERROR 1644 (45000): week16 forced failure after employee insert; employee_rows=1

ROLLBACK;
```

Two details matter:

1. **`employee` uses an IDENTITY id**, so its `INSERT` executes before the
   ledger insert. The trigger counts the employee row it can see inside the
   still-open transaction: `employee_rows=1`. If the failure had happened before
   the employee insert, the count would be `0` and the test would be weaker.
2. **The message is evidence.** It is preserved in
   `evidence/01-runtime-cases.txt`; the assertion looks for the literal
   `employee_rows=1`.

After `ROLLBACK`, neither table has a row. The commit case is the mirror image:

```sql
START TRANSACTION;
INSERT INTO employee (...);                 -- C1
INSERT INTO salary_changes (... 'HIRE' ...);
COMMIT;
```

The report account is a different connection and a different MySQL identity.
When it reads `v_employee_salary` and sees the new 4,250.00 row, the row is
durable — not a first-level cache, not an uncommitted read. That is why
`02-report-view-after-commit.txt` matters more than a same-session `SELECT`.

---

## 4. Least privilege: identity is part of correctness

There are three accounts in the story:

| Account | Purpose | Grants | What it must NOT do |
| --- | --- | --- | --- |
| `root` | setup only | everything | never used by the app |
| `webdev2_test@localhost` | the application | DML on the three domain tables; `SELECT` on `auth_user` | read the report view, change the schema, `UPDATE` the ledger |
| `webdev2_report@localhost` | reporting | `SELECT` on `v_employee_salary` only | read `employee` / `salary_changes`, write anything |

The harness does not just list the grants; it attempts the forbidden operations
and records the refusals. This is a fresh connection each time, and a valid read
before and after proves the refusal is about privileges, not a broken login:

```
SELECT on the report view  -> ERROR 1142 SELECT command denied ... 'v_employee_salary'
CREATE TABLE               -> ERROR 1142 CREATE command denied ...
ALTER TABLE                -> ERROR 1142 ALTER command denied ...
UPDATE salary_changes      -> ERROR 1142 UPDATE command denied ...
valid read                 -> still works
```

The missing `UPDATE` grant on `salary_changes` is deliberate: the ledger is
append-only. An application bug cannot rewrite history; it can only append a
correction row. The report account is read-only **and** table-scoped: a report
bug cannot see salary rows that are not in the view, and cannot touch the base
tables at all.

The real development database was also re-read with its original Week 15
accounts, `hr_app` / `hr_report`, not just the disposable copy. That check is in
`05-real-database-report.txt` and is read-only.

---

## 5. EXPLAIN: reading a plan instead of guessing

**EXPLAIN** asks MySQL to show the plan it would use, without running the
query. In MySQL 9 the default output is a tree; `FORMAT=TRADITIONAL` gives the
classic table with `type`, `key`, `rows` and `Extra`. The column that matters
most for this week is `Extra`:

- `Using filesort` — MySQL read the matching rows and then sorted them in
  memory/temp space. It could not use an index order.
- `Backward index scan` — MySQL walked an index backwards, so the requested
  `ORDER BY ... DESC` came for free.
- `Using index` — the index alone answered the query (a covering index); the
  table was not touched.

The measured query is a realistic history page:

```sql
SELECT id, amount_change, reason, changed_at
  FROM salary_changes
 WHERE employee_id = 9001
 ORDER BY changed_at DESC
 LIMIT 20;
```

At 20,001 ledger rows for one employee, the plan changes exactly as the theory
predicts:

| | Before the migration | After the migration |
| --- | --- | --- |
| Index chosen | `idx_salary_changes_employee (employee_id)` | `idx_salary_changes_employee_changed (employee_id, changed_at)` |
| `Extra` | `Using filesort` | `Backward index scan` |
| Work | read all 20,001 matching rows, then sort, then take 20 | read the 20 newest directly |
| `EXPLAIN ANALYZE` | about 40.7 ms | about 5.4 ms |

The numbers are from `evidence/06-explain-before-index.txt` and
`evidence/08-explain-after-index.txt`. The `rows` estimate in the traditional
plan stays around 10,101 in both cases because the estimate is about the filter,
not the sort; the `Extra` column and the actual timing tell the real story.
Reading only `rows` would have hidden the win.

### The index trade-off

An index is not free. `(employee_id, changed_at)` adds one entry to maintain on
every ledger `INSERT`, plus disk. The ledger is append-only and every history
view/report filters by employee and orders by time, so the read win is worth the
write cost. If the workload were write-only, the extra index would be pure
overhead.

Why this order `(employee_id, changed_at)` and not the reverse? The leftmost
column must match the equality filter (`WHERE employee_id = ?`); the second
column then supplies the order. `(changed_at, employee_id)` would not help this
query at all.

### Migration ownership

`docs/week13/schema.sql` still owns the base schema. This week's index is a
separate file,
`migration_add_salary_changes_employee_changed_at.sql`, owned by INFOMAN1 Week
16. That separation matters:

- Hibernate runs with `spring.jpa.hibernate.ddl-auto=none`, so **the
  application never changes the schema**. A schema change is a reviewed file,
  not a side effect of starting a jar.
- The migration is additive: no column, row or result changes. It is safe to
  deploy before the build that benefits from it.
- It uses `ALGORITHM=INPLACE, LOCK=NONE`, so InnoDB builds the secondary index
  while the table stays readable and writable. A very old server may not support
  that; the file says what to do then.
- Rollback is one line: `DROP INDEX idx_salary_changes_employee_changed ON
  salary_changes;`.

A real deployment runs it as a DBA/CI step after a backup. The verification
script runs it as `root` against the disposable database, then checks
`information_schema.STATISTICS` for the exact column order. The final state
(`10-final-state.txt`) shows the index still present after cleanup.

---

## 6. The cross-layer defect: correct data, unhelpful answer

The database-side test trigger exposes a gap that has nothing to do with data
integrity. One request, three layers, three different behaviours:

```
HTTP      POST /api/employees  -> 500 {"message":"An unexpected error occurred"}
service   transaction rolls back, nothing written
MySQL     ERROR 1644 (45000): week16 forced failure ... employee_rows=1
```

The data is safe: after the failure, `TRG01` / `TRG02` do not exist and the
counts are back to `8` employees / `11` ledger rows. The problem is the
**answer**. The same API returns a clean `409` for a duplicate `emp_code`,
because `DuplicateKeyException` is a `DataIntegrityViolationException` and the
handler maps that family. A user-defined `SIGNAL` with SQLSTATE `45000` becomes
an `UncategorizedSQLException`, which is a `DataAccessException` but **not** an
integrity violation, so it reaches the catch-all handler and becomes a generic
`500`.

That distinction is the lesson: "the transaction rolled back" and "the client
was told why" are different guarantees. A 500 is acceptable for a truly
unexpected programming error; for a database rejection it is a dead end for the
user and for support. The recommended fix is a narrow
`@ExceptionHandler(DataAccessException.class)` that logs the SQLSTATE and the
constraint name at `ERROR` with a correlation id, and returns a safe `409` or
`503` ("The database rejected this change; nothing was saved"). Never put raw
SQL text in the response.

This is recorded as **D19** in `defects.md`, with the reproduction and the
proposed patch. It is a reporting/contract defect, not a data-loss defect; the
rollback proof is in the same evidence file.

---

## 7. Hand-checked totals

A report is only trustworthy if a human can recompute it. Two totals are used:

**Disposable seed, after the committed create and raise:**

```
seed salaries                 50,900.00
+ C16A1 salary                 4,250.00
= view current_salary         55,150.00
= view ledger_total           55,150.00
view rows                          9
view drift                      0.00
```

Engineering alone is `7,500 + 6,800 + 7,500 + 4,250 = 26,050.00`, which matches
the per-department row in `02-report-view-after-commit.txt`.

**Real development database:**

```
view rows                         15
view current_salary       1,131,000.00
view ledger_total         1,131,000.00
view drift                      0.00
employee 2 (Rico Jimenez)   131,050.00
  126,050.00 HIRE + 5,000.00 RAISE = 131,050.00
```

Both totals reconcile. The view is not just returning rows; it is checking the
invariant on every read.

---

## 8. What "missing" means at SQL level

`SELECT ... WHERE id = -1` is not an error. It is **zero rows**. `UPDATE` and
`DELETE` with no match are successful statements with `ROW_COUNT() = 0`. The
database has no concept of "404"; that is the service turning zero rows into
`ResourceNotFoundException`. `10-final-state.txt` and the C10 block keep that
distinction visible, because a test that expects an exception for a missing row
is testing the wrong layer.

The same applies to an empty report: Marketing has no employees in the seed, so
the view returns no rows — not a row of `NULL`s. The UI's empty state and the
report's zero-row result are the same fact seen through two interfaces.

---

## 9. How to run it

```powershell
# Local secrets only; never committed.
. "$env:TEMP\opencode\week16-secrets.ps1"

# Build the application jar once.
cd C:\Users\User\webdev2
.\mvnw.cmd -B -DskipTests package

# Run the whole INFOMAN1 suite: rebuild DB, 18 cases, EXPLAIN, migration,
# cross-layer probe, evidence files.
cd C:\Users\User\infoman1\week16
.\verification.ps1
```

The runner refuses to touch anything whose name is not `webdev2_week16_test`,
stops any process on port 8082 before rebuilding, and writes `00-run-summary.txt`
plus the numbered evidence files. A failed assertion throws immediately, so a
green summary is meaningful.

---

## 10. Limits worth stating

- One MySQL version (9.7.2), one OS, one machine. `INPLACE`/`LOCK=NONE` is
  documented but not tested against an older server.
- The rollback proof uses a trigger installed **only** in the disposable
  database. It is a test instrument, not a production constraint; the production
  database has no such trigger.
- The index measurement uses 20,001 synthetic ledger rows for one demo employee.
  The schema and table are real; the row volume is constructed so the plan is
  representative. At the 11-row seed size, MySQL may scan the table and the
  index difference is not observable.
- The invariant `salary = SUM(ledger)` is enforced by the application. A direct
  SQL repair or import can break it; the view then reports non-zero drift.
  Adding a database trigger to enforce it is a design choice with its own write
  cost, not something this week silently assumes.
- The real-database check is read-only by design. All destructive cases run on
  the disposable copy.

---

## 11. The one-sentence version

The schema stops bad *rows*; the transaction stops half-finished *changes*; the
grants stop the wrong *identity*; the index makes the *read* scale; and the view
tells you when the cached total and the ledger disagree. Week 16 tests each of
those claims separately, because a single green "it works" cannot.
