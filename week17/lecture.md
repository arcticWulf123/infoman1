# Week 17 lecture - a database release you can hand over

Week 16 proved what the database does under test. Week 17 asks whether that
database can be installed, backed up, restored and handed to someone else
without the original laptop.

The release is a small, versioned bundle:

```
week17/release/
  schema.sql
  seed.sql
  views.sql
  migrations/001_add_salary_changes_employee_changed.sql
  access_control.sql
  access_control_maintenance.sql
  execution_order.md
```

The revision is **`wk17-1`**. The WEBDEV2 application branch `week17` uses the
same revision, the same table names and the same column names.

---

## 1. What makes a release reproducible?

A release must answer four questions with files, not memory:

1. **Objects** - what tables, columns, constraints, indexes and views exist?
2. **Data** - what rows may ship, and are they safe?
3. **Access** - who may connect, and what may they touch?
4. **Proof** - what was executed, and what did it actually return?

Week 13's schema was a good start, but its seed depended on the Week 8 backup
table `employee_week8_backup`. A new machine does not have that table. Week 17
replaces it with `release/seed.sql`, a self-contained fictional data set:

```
departments 6 | employees 8 | ledger rows 11 | payroll 50,900.00
view rows 8   | drift 0.00
```

Every number is small enough to check by hand. If a fresh install produces a
different number, the install is wrong. That is a stronger test than "the app
opened".

---

## 2. The one invariant

```
department 1 ---- * employee 1 ---- * salary_changes
```

`employee.salary` is a cached value. `salary_changes` is the source of truth.
The invariant is:

```
employee.salary = SUM(salary_changes.amount_change)   for every employee
```

The view exposes any disagreement:

```sql
ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
```

`drift = 0.00` means the cache and the ledger agree. Every release check starts
or ends with that number.

Why keep the cache? Summing a ledger on every list page is expensive; reading
one employee row is cheap. The price is that two writes must be atomic. The
application does both in one transaction; the database tests prove that a
failure after the first write leaves nothing behind.

---

## 3. Install order is a safety mechanism

The documented order is:

```powershell
mysql ... $db < release/schema.sql
mysql ... $db < release/migrations/001_add_salary_changes_employee_changed.sql
mysql ... $db < release/seed.sql
mysql ... $db < release/views.sql
mysql ... $db < release/access_control.sql   # local substituted copy
```

Why not one giant script?

- `schema.sql` creates the contract. Running it twice fails loudly instead of
  overwriting data.
- The migration is additive and idempotent: it checks `information_schema`
  before adding the composite index.
- `seed.sql` uses only `INSERT`; no `TRUNCATE`, `DELETE` or `DROP`.
- `views.sql` installs code, not data.
- Grants run after the objects they name exist.

The view deserves special attention. A dump of a view can contain

```sql
DEFINER=`source_user`@`localhost`
```

Restoring that on another machine fails if the account does not exist. The
release avoids the problem by not dumping the view: the maintainer installs
`views.sql`, so the definer is the maintainer's own account. This is a
portability decision, not an accident.

---

## 4. Constraints and application rules are different layers

The schema enforces:

- primary keys and unique employee code / department name;
- foreign keys from employee to department and from salary_changes to
  employee;
- a CHECK on employee status (`ACTIVE`, `ON_LEAVE`, `INACTIVE`);
- a CHECK on salary reason (`HIRE`, `RAISE`, `BONUS`, `DEDUCTION`,
  `ADJUSTMENT`).

It does **not** enforce "an employee with post-hire history cannot be deleted".
That is a business rule implemented by the application, because the rule needs
to look at the number of ledger rows, not just one row. The database still
protects the child rows: deleting employee 1 directly fails with `ERROR 1451`
because ledger rows reference it.

Both layers should agree:

| Action | Application | Database |
| --- | --- | --- |
| delete a HIRE-only employee | allows, deletes HIRE then employee | FK allows it once children are gone |
| delete an employee with a raise | `409` with a readable message | FK would refuse the parent delete |
| duplicate employee code | `409` | unique key `1062` |
| invalid status | `400` | CHECK `3819` |

This is why the UAT checks both the HTTP answer and the SQL answer. A friendly
message does not replace the constraint, and a constraint does not replace the
message.

---

## 5. Least privilege and an append-only ledger

The runtime account gets:

```sql
GRANT SELECT, INSERT, UPDATE, DELETE ON <DB>.department    TO '<RUNTIME_USER>'@'localhost';
GRANT SELECT, INSERT, UPDATE, DELETE ON <DB>.employee      TO '<RUNTIME_USER>'@'localhost';
GRANT SELECT, INSERT, DELETE         ON <DB>.salary_changes TO '<RUNTIME_USER>'@'localhost';
GRANT SELECT                         ON <DB>.auth_user      TO '<RUNTIME_USER>'@'localhost';
```

Two omissions matter:

- **No `UPDATE` on `salary_changes`.** A correction is a new ledger row, not a
  rewrite of history. This makes an audit trail possible.
- **No DDL.** The schema is installed from reviewed files, never by the
  application at startup. The shipped profile uses
  `spring.jpa.hibernate.ddl-auto=none`.

The report account is narrower still: `SELECT` on `v_employee_salary` only. It
cannot read the base tables. The UAT proves this with `ERROR 1142`, not with a
comment.

A real issue found this week: the first restore target reused the source
account names. The grant template starts with `REVOKE ALL PRIVILEGES`, so
provisioning the target silently removed the source grants. The fix is one
account pair per installed database:

```
source  -> wk17_runtime        / wk17_report
restore -> wk17_restore_runtime / wk17_restore_report
```

---

## 6. Backup, sanitize, restore

The backup identity is not the application identity:

| Account | Privileges |
| --- | --- |
| `wk17_backup` | `SELECT`, `SHOW VIEW`, `TRIGGER`, `LOCK TABLES` on the source |
| `wk17_restore` | `CREATE`, `INSERT`, `ALTER`, `INDEX`, `REFERENCES`, `SELECT` on the target |

The dump names the four tables explicitly:

```powershell
mysqldump -h 127.0.0.1 -P 3307 -u wk17_backup `
  --single-transaction --no-tablespaces --skip-add-drop-table --skip-add-locks `
  --skip-masking-policies --set-gtid-purged=OFF --no-create-db --skip-comments `
  infoman1_week17_source department employee salary_changes auth_user
```

What each flag prevents:

- `--no-create-db`: no `CREATE DATABASE` in the dump, so it cannot create or
  select a database by itself.
- `--skip-add-drop-table`: no `DROP TABLE`, so it can only create into an empty
  target.
- `--skip-add-locks`: the restore account does not need `LOCK TABLES`.
- `--skip-masking-policies`: MySQL 9 otherwise tries to read a global policy
  table the backup account is not allowed to see.
- `--single-transaction`: a consistent InnoDB snapshot without blocking the
  source for the whole export.

After dumping, the rehearsal strips any `DEFINER=` line and asserts that no
`CREATE DATABASE`, `USE` or `DROP TABLE` survived. A dump is data produced by a
tool; it is not automatically safe.

Restore goes into a **new empty** `infoman1_week17_restore`. The source is never
dropped or overwritten. The view and grants are re-installed from reviewed SQL,
because a dump does not contain accounts or grants.

---

## 7. Verify the restore, not just the row count

The rehearsal checks:

1. counts and selected business rows (`E1001`, `W17A`);
2. the report view totals and `drift = 0.00`;
3. the constraints still reject a duplicate code, a bad status and a bad
   foreign key;
4. the runtime account still cannot rewrite the ledger or create a table;
5. the report account still cannot read a base table;
6. the packaged application connects to the target and performs a salary
   change plus a create/delete round trip.

Step 6 is the one people skip. A restore can have the right row counts and
still be unusable if a grant or a view is missing. The application workflow is
the proof that the restore is a working database, not just a copy of bytes.

Observed:

```
restore: 9 employees / 13 ledger / 55,321.00 / view 9 / drift 0.00
app:     +50 RAISE -> 4,471.00; create/delete round trip
after:   9 employees / 14 ledger / 55,371.00 / view 9 / drift 0.00
```

---

## 8. UAT is evidence, not a description

The SQL UAT is in `verification.sql` and `report_checks.sql`. It covers:

1. create + read, inside a transaction;
2. update, inside the same transaction;
3. delete policy: history refused by the FK; HIRE-only employee deleted
   ledger-first;
4. report totals and department grouping as the report account;
5. atomic workflow with a forced failure after the employee insert;
6. privilege denials.

Every write is rolled back, so the release state is unchanged. The trigger
reports `employee_rows=1`, which proves the failure happened after the first
write, not before it.

The application-level UAT in `webdev2/docs/week17/uat.md` adds 18 browser
checks, including restart persistence. The two suites use the same schema and
the same accounts, so they support each other rather than testing different
systems.

---

## 9. Handoff checklist

- [x] `schema.sql`, `seed.sql`, `views.sql`, migration and grants in `release/`
- [x] clean install reproduced 6 / 8 / 11 and drift 0.00
- [x] restricted runtime and report accounts verified with denials
- [x] backup as `wk17_backup`, restore as `wk17_restore`
- [x] dump inspected: no DEFINER, no CREATE DATABASE, no USE, no DROP TABLE
- [x] restore into a new empty target, source untouched
- [x] counts, rows, view, constraints and grants checked
- [x] app connected to the restored target and completed a workflow
- [x] UAT executed, dated and recorded with limitations
- [x] same object names and revision as WEBDEV2 `week17`

That checklist is the release. The code is only one of its rows.
