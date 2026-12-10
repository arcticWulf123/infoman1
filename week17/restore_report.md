# Week 17 restore report - backup and restore rehearsal

**Result: PASS.** The synthetic source was dumped, sanitized, restored into a
new empty target, verified with SQL, and exercised by the packaged application.

| Item | Value |
| --- | --- |
| Date | 2026-12-10, 15:36 +08:00 |
| Tester | Course author, local rehearsal |
| Source | `infoman1_week17_source` (9 employees after UAT) |
| Target | `infoman1_week17_restore` (new, empty) |
| Backup account | `wk17_backup@localhost` |
| Restore account | `wk17_restore@localhost` |
| Runner | `C:\Users\User\webdev2\docs\week17\backup_restore_rehearsal.ps1` |
| Evidence | `evidence/` in this folder |

---

## 1. Safety boundaries

- Only the two named disposable databases were touched.
- The source was read, never written, during dump/restore.
- The target was created empty; the dump contains no `DROP TABLE`, so it can
  only create.
- `infoman1_week8` was not accessed.
- No system database, no real personal data, no production dump.

---

## 2. Dump

Command shape (the script supplies the environment password):

```powershell
mysqldump -h 127.0.0.1 -P 3307 -u wk17_backup `
  --single-transaction --no-tablespaces --skip-add-drop-table --skip-add-locks `
  --skip-masking-policies --set-gtid-purged=OFF --no-create-db --skip-comments `
  infoman1_week17_source department employee salary_changes auth_user |
  Set-Content -Path source_dump_raw.sql -Encoding ASCII
```

Why the flags:

| Flag | Reason |
| --- | --- |
| `--single-transaction` | consistent InnoDB snapshot without long write locks |
| `--no-tablespaces` | no general tablespace metadata to restore |
| `--skip-add-drop-table` | a restore cannot drop an existing table |
| `--skip-add-locks` | restore account does not need `LOCK TABLES` |
| `--skip-masking-policies` | MySQL 9 reads a global policy table the backup account cannot see |
| `--set-gtid-purged=OFF` | no GTID statements on a local server |
| `--no-create-db` | no `CREATE DATABASE` / `USE` in the dump |
| `--skip-comments` | smaller, easier to inspect |

The four tables are named explicitly. The view is **not** dumped.

### Inspection of the sanitized dump

`evidence/dump_inspection.txt`:

```
Size bytes: 6275
CREATE TABLE: department, employee, salary_changes, auth_user
DEFINER occurrences: 0
CREATE DATABASE occurrences: 0
USE statements: 0
DROP TABLE occurrences: 0
INSERT INTO salary_changes: 1 (multi-row statement)
```

The sanitizer also removes any `DEFINER=` line as defence in depth. Nothing was
removed in this run because the view and routines were not in the dump.

The committed copy of `source_dump_sanitized.sql` replaces the `auth_user`
`INSERT` rows with a comment. Those rows contain BCrypt hashes of local test
passwords; they are not needed as evidence and must not be stored in Git. The
rehearsal itself restored the real rows, and `provision_users.ps1` recreates
them with fresh hashes.

---

## 3. Restore

```powershell
# Empty target, created by the maintainer
CREATE DATABASE infoman1_week17_restore
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;

# Restore as the restricted identity
mysql -h 127.0.0.1 -P 3307 -u wk17_restore infoman1_week17_restore < source_dump_sanitized.sql

# Install the view from versioned code, not from the dump
mysql -h 127.0.0.1 -P 3307 -u root infoman1_week17_restore < release/views.sql

# Re-provision target accounts from the sanitized template
# (access_control.sql with target DB + wk17_restore_runtime/report)
```

The view is installed by the maintainer, so its `DEFINER` is the maintainer
account (`root@localhost`), not a source application account that may not exist
on the target. This is the portability fix for the usual
`DEFINER=`source_user`@`localhost`` restore failure.

A dump does not contain MySQL accounts or grants, so the target runtime and
report accounts are created from the same sanitized template as the source.
They use distinct names (`wk17_restore_runtime`, `wk17_restore_report`).

---

## 4. Verification after restore

### 4.1 Counts and selected rows

`evidence/restore_summary.txt`:

```
departments  employees  ledger_rows  payroll
6            9          13           55321.00

id  emp_code  first_name  last_name  salary
1   E1001     Ada         Lovelace   7500.00
9   W17A      ReleaseUpdated Candidate 4421.00

view_rows  drift
9          0.00
```

`W17A` is the employee created during the source UAT, so the restore proves
both seed and post-seed business data moved.

### 4.2 View

`evidence/restored_grants_and_view.txt` shows `v_employee_salary` installed with
`DEFINER=\`root\`@\`localhost\``. The report account can read it and nothing
else.

### 4.3 Constraints

`evidence/restore_constraint_checks.txt`:

| Attempt | Expected | Observed |
| --- | --- | --- |
| duplicate `E1001` | duplicate-key error | `ERROR 1062 ... uk_employee_emp_code` |
| status `RETIRED` | CHECK violation | `ERROR 3819 ... chk_employee_status` |
| `department_id = 999` | foreign-key violation | `ERROR 1452 ... fk_employee_department` |
| row count after the three failures | unchanged | still 9 employees / 14 ledger / 55,371.00 |

The employee count is 9 and ledger 14 after the application workflow described
below. No failed insert added a row.

### 4.4 Grants

`evidence/restored_grants_and_view.txt` includes all six identities:

```
wk17_runtime          source DML, no ledger UPDATE
wk17_report           source view only
wk17_restore_runtime  target DML, no ledger UPDATE
wk17_restore_report   target view only
wk17_backup           source read + dump metadata
wk17_restore          target create/insert/alter/index/references/select
```

Observed denials:

- `wk17_report` reading `employee` -> `ERROR 1142`;
- `wk17_runtime` updating `salary_changes` -> `ERROR 1142`;
- `wk17_runtime` creating a table -> `ERROR 1142`.

### 4.5 Application against the restore target

The packaged jar was started on port 8084 with:

```
DB_URL  = jdbc:mysql://127.0.0.1:3307/infoman1_week17_restore...
DB_USER = wk17_restore_runtime
```

`evidence/restore_app_workflow.txt`:

```
health=UP/UP
restored_total=9
restored_W17A=id=9 salary=4421.00 job=Verifier II
salary_change=RAISE currentSalary=4471.00
created_id=15 code=R17C
delete_status=204
final_total=9
history_rows=3 latest=RAISE 50.00 currentSalary=4471.00
```

`evidence/restored_after_app.txt`:

```
employees 9 | ledger_rows 14 | payroll 55371.00
view_rows 9 | drift 0.00
roundtrip_rows 0
```

The application completed a two-write salary transaction and a create/delete
round trip on the restored database, and the view still reports zero drift.

---

## 5. Problems found and fixed

| Problem | Cause | Fix |
| --- | --- | --- |
| dump failed on `column_masking_policy` | MySQL 9 dumps masking policies by default; backup account cannot read them | `--skip-masking-policies` |
| restore failed on `LOCK TABLES` | dump emitted table locks; restore account intentionally lacks that grant | `--skip-add-locks` |
| source grants disappeared after targeting the restore DB | target reused `wk17_runtime`; the template starts with `REVOKE ALL` | distinct `wk17_restore_runtime` / `wk17_restore_report` accounts |
| view definer portability | a dump of the view would name the source account | do not dump the view; install `views.sql` as maintainer |

These were real failures in the rehearsal, not hypothetical notes. Each fix was
re-run and is reflected in the evidence.

---

## 6. Final state

| Database | Rows | View | Notes |
| --- | --- | --- | --- |
| `infoman1_week17_source` | 9 employees / 13 ledger / 55,321.00 | 9 / drift 0.00 | untouched by the restore |
| `infoman1_week17_restore` | 9 employees / 14 ledger / 55,371.00 | 9 / drift 0.00 | after the app workflow |

The source and target differ only by the `+50 RAISE` applied to the target
during the app workflow. Counts, keys and the view invariant agree.

---

## 7. Limitations

- This is a local disposable rehearsal, not a remote host. The dump/restore
  commands are the same; only the connection details change.
- `--single-transaction` assumes InnoDB tables. That is true for this release.
- The dump excludes views by design. A future release with stored routines
  must handle their `DEFINER` the same explicit way.
- The backup/restore accounts are rehearsal identities; they are not used by
  the running application.
