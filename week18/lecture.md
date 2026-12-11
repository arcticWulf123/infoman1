# Week 18 lecture - the database as a deliverable

The application half answers "does the workflow work?". This half answers a
different question:

> Could somebody else install this database, prove its rules, break it safely, and
> recover it without asking me?

The answer is a small set of reviewed SQL files, three restricted accounts, and
evidence that the rules were actually executed.

---

## 1. The model in one picture

```text
department 1 ---- * employee 1 ---- * salary_changes

    id, name        id, emp_code (unique),       id, employee_id,
                    first_name, last_name,       amount_change, reason,
                    job_title, salary,           changed_at
                    hire_date, status,
                    department_id
```

Four tables in total; `auth_user` is the fourth and holds application logins.

| Relationship | Constraint | What it protects |
| --- | --- | --- |
| `employee.department_id` -> `department.id` | foreign key | an employee cannot belong to a department that does not exist |
| `salary_changes.employee_id` -> `employee.id` | foreign key | a ledger row cannot belong to a missing employee |
| `employee.emp_code` | unique | two people cannot share a payroll code |
| `employee.status` | `CHECK` | only known employment states are stored |
| `salary_changes.reason` | `CHECK` | only known reasons are stored |

Two consequences worth stating out loud in a defense:

1. The foreign key **blocks** deleting an employee who has ledger rows. That is a
   database refusal, not an application rule. The application turns the refusal
   into a friendly `409`; both layers exist on purpose.
2. `emp_code` is `CHAR(5)` and unique. Business keys are attractive and dangerous;
   here it is a payroll code that a human reads, so it is constrained but the
   surrogate `id` is still the primary key.

---

## 2. Normalization

The schema is in third normal form. The short argument, using the actual columns:

**First normal form - atomic values.** No column stores a list. A department is
one id, not a comma-separated string; a salary history is a row per change, not a
text field.

**Second normal form - no partial dependency.** Every table has a single-column
primary key (`id`), so no non-key column can depend on part of a composite key.
The ledger's `amount_change` depends on the whole ledger row, not on the employee
alone.

**Third normal form - no transitive dependency.** The department name lives once,
in `department`. `employee` stores `department_id`, not the name. If a department
is renamed, exactly one row changes; no employee row can disagree with another.

The one deliberate exception is `employee.salary`, which is derivable from
`salary_changes`:

```text
employee.salary = SUM(salary_changes.amount_change)
```

That is a **controlled denormalization**. It is not a normalization mistake; it is
a cache, chosen because list pages read salary constantly and history rarely. The
cost is that every salary write must update both places in one transaction, and the
mitigation is the `drift` column in the view, which makes a disagreement visible.

### Why status and reason are `CHECK`, not lookup tables

`status` (ACTIVE, ON_LEAVE, TERMINATED) and `reason` (HIRE, RAISE, BONUS) are small,
stable, code-owned vocabularies. A lookup table would add two joins to prove a value
that the application enum already owns. A `CHECK` constraint keeps the database
honest with one line and no join.

If those vocabularies needed to change at run time, or carry attributes such as a
display label or an accounting code, they should become tables. They do not, so
they are checks. That is the tradeoff, stated in one sentence.

---

## 3. The view, and why `drift` exists

`v_employee_salary` joins employee, department and the ledger, and pre-aggregates:

| Column | Meaning |
| --- | --- |
| `department` | department name, resolved through the foreign key |
| `current_salary` | the cached `employee.salary` |
| `ledger_total` | `SUM(amount_change)` for that employee |
| `drift` | `current_salary - ledger_total` |

`drift` is the consistency check. Reading it for every row is a single query:

```sql
SELECT COUNT(*) AS rows_, ROUND(SUM(drift), 2) AS drift FROM v_employee_salary;
-- 8 | 0.00
```

That is much stronger than a comment saying "the data is consistent". During
rehearsal a ledger row was zeroed by mistake, and this query reported
`drift 7,000.00` immediately. The break was visible in one line instead of being
discovered months later.

The view is **code, not data**. It is installed from `release/views.sql`, and it is
not dumped. A dumped view carries a `DEFINER=` clause, which fails to restore on a
machine where that account does not exist. Installing the view from reviewed SQL
avoids the trap entirely.

### Why Marketing is missing from the report

The department rollup uses an inner join through the view. A department with no
employees produces no row. That is correct: inventing a `0` row would be a report
choice, not a fact. If the business wants empty departments listed, that is a
`LEFT JOIN` from `department`, and it should be a deliberate decision.

---

## 4. Transactions: all-or-nothing, and a demonstration of partial undo

### 4.1 What the application relies on

A salary change touches two tables:

```sql
UPDATE employee SET salary = salary + 100 WHERE id = ?;
INSERT INTO salary_changes (employee_id, amount_change, reason) VALUES (?, 100, 'RAISE');
```

If the second statement fails, the first must not survive. Otherwise the cached
salary would be higher than the ledger, which is exactly the drift the view
detects. The application wraps both in one transaction and locks the employee row
first, so two managers cannot interleave.

The test that proves it forces a failure **after** the first write, using a
trigger:

```sql
IF NEW.amount_change = 999999.99 THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'forced failure after employee insert';
END IF;
```

Order matters. A failure before the insert would prove nothing, because there would
be nothing to undo.

### 4.2 Savepoints: undoing part of the work

`ROLLBACK TO SAVEPOINT` returns to a marked point inside an open transaction and
leaves the transaction open. The verified sequence:

```text
baseline                    7500.00 | 2 rows | drift 0.00
both pairs in the txn       8000.00 | 4 rows | drift 0.00
after ROLLBACK TO SAVEPOINT 7700.00 | 3 rows | drift 0.00
after full ROLLBACK         7500.00 | 2 rows | drift 0.00
```

The `7700.00 / 3 rows` line is the evidence: the +200 pair survived, the +300 pair
was undone, and the transaction was still open. A plain `ROLLBACK` cannot express
"keep the first half", which is why savepoints exist.

The application does not use savepoints. It uses one all-or-nothing transaction,
because a half-applied salary change is never a valid business state. The savepoint
demo exists to show the mechanism and the difference between the two kinds of undo.

---

## 5. Least privilege

The database refuses work that the application should never do. Verified grants:

| Account | Privileges | Denied on purpose |
| --- | --- | --- |
| `wk17_runtime` | `SELECT` on `auth_user`; `SELECT, INSERT, UPDATE, DELETE` on `department` and `employee`; `SELECT, INSERT, DELETE` on `salary_changes` | `UPDATE` on `salary_changes`, all DDL |
| `wk17_report` | `SELECT` on `v_employee_salary` | every base table |
| `wk17_backup` | `SELECT`, `SHOW VIEW`, `TRIGGER`, `LOCK TABLES` on the source | any write |
| `wk17_restore` | `CREATE`, `INSERT`, `ALTER`, `INDEX`, `REFERENCES`, `SELECT` on the target | the source |

Two gaps carry real meaning:

- **No `UPDATE` on `salary_changes`.** The ledger is append-only. A correction is a
  new row, so history cannot be rewritten - not by the application, and not by a
  bug in the application.
- **No DDL for the runtime account.** The schema is installed from reviewed files,
  never by the application at startup. `ddl-auto=none` on the application side is
  the matching half of that decision.

The demonstration is the errors themselves:

```text
UPDATE salary_changes SET amount_change = 0 WHERE id = 1;
-- ERROR 1142 (42000): UPDATE command denied to user 'wk17_runtime'@'localhost'

SELECT COUNT(*) FROM employee;
-- ERROR 1142 (42000): SELECT command denied to user 'wk17_report'@'localhost'
```

`ERROR 1142` is the proof. A comment saying "restricted" proves nothing.

Grant and revoke are one mechanism: `GRANT` adds a privilege, `REVOKE` removes it,
and the next connection is judged by the grants in force. The release template
begins with `REVOKE ALL`, which is why the restore rehearsal must not reuse the
source account names - see section 7.

---

## 6. Backup and restore

### 6.1 The dump

```powershell
mysqldump -h 127.0.0.1 -P 3307 -u wk17_backup `
  --single-transaction --no-tablespaces --skip-add-drop-table --skip-add-locks `
  --skip-masking-policies --set-gtid-purged=OFF --no-create-db --skip-comments `
  infoman1_week17_source department employee salary_changes auth_user > backup.sql
```

Each flag removes a capability the dump does not need:

| Flag | Removes | Why |
| --- | --- | --- |
| `--no-create-db` | `CREATE DATABASE` | the dump cannot create or choose a database |
| `--skip-add-drop-table` | `DROP TABLE` | it can only create into an empty target |
| `--skip-add-locks` | `LOCK TABLES` | the restore account does not need it |
| `--single-transaction` | long table locks | consistent InnoDB snapshot |
| `--skip-masking-policies` | a global policy read | MySQL 9 fails there for a restricted account |
| `--set-gtid-purged=OFF` | GTID statements | not meaningful on this local server |

### 6.2 Sanitization is asserted, not assumed

After the dump, every `DEFINER=` line is stripped. Then the script asserts that no
`DEFINER=`, `CREATE DATABASE`, `USE` or `DROP TABLE` survived. If any did, the
rehearsal throws instead of continuing.

### 6.3 Restore into a new empty target

The source is never dropped or overwritten. The target
`infoman1_week17_restore` starts empty, receives the four tables, and then receives
the things a dump cannot carry:

- the view, from `release/views.sql`;
- the grants, from the sanitized template, under **new** account names
  (`wk17_restore_runtime`, `wk17_restore_report`).

### 6.4 Verification is behavioural

```text
6 departments | 8 employees | 11 ledger rows | payroll 50,900.00
v_employee_salary: 8 rows, 50,900.00, drift 0.00
wk17_restore_runtime cannot UPDATE salary_changes -> ERROR 1142
wk17_restore_report  cannot SELECT employee       -> ERROR 1142
```

Row counts alone would not prove a usable copy. The view must work, the restricted
accounts must still be restricted, and the packaged application must be able to
connect and complete a salary change.

---

## 7. The bug worth telling

The first restore rehearsal reused `wk17_runtime` on the target. Provisioning the
target ran `REVOKE ALL PRIVILEGES` on that account - which is the first statement in
the grant template - and silently removed the **source** grants. The source
database was still intact, but the application could no longer use it.

The fix is one account pair per installed database:

```text
source  -> wk17_runtime         / wk17_report
restore -> wk17_restore_runtime / wk17_restore_report
```

Two lessons:

1. A grant template that starts with `REVOKE ALL` is a loaded weapon when account
   names are shared between environments.
2. This class of bug only appears when two environments are real at the same time.
   It cannot be found by reading the template.

---

## 8. Handoff

`week17/release/execution_order.md` fixes the order:

```text
schema.sql -> migrations -> seed.sql -> views.sql -> grants
```

- the schema is the contract and must fail loudly if run twice;
- the migration is additive and idempotent, and checks `information_schema` first;
- the seed contains only `INSERT`, so a wrong target cannot be wiped;
- the view is code and is installed, not dumped;
- grants come last, after the objects they reference exist.

Every claim in the checklist has a file behind it. That is the difference between a
handoff and a description.

---

## 9. Limitations

- One instance, one machine. No replication, failover or off-site copy.
- The restore rehearsal is a documented procedure, not a scheduled job.
- `drift` detects a broken cached total; repairing it is a deliberate new ledger
  row, not an automatic correction.
- Append-only is enforced by grants, not by triggers. A superuser could still
  rewrite the ledger, which is why the application never connects as one.
- `CHECK` constraints cover status and reason; richer validation lives in the
  application, so the database alone will not reject every business mistake.
- The report view is not exposed over HTTP.

---

## 10. What to carry forward

- Model the facts (ledger), cache the totals, and give the cache a visible
  consistency check.
- Let the database enforce what it can: keys, uniques, checks, foreign keys.
- Give each environment its own accounts, and never share names across them.
- Prefer reviewed SQL over application-generated schema.
- Do not dump what you can reinstall from code.
- Prove a restore by using it, not by counting rows.
- Record the errors that prove a rule works; `ERROR 1142` is evidence.
