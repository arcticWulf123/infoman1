# Week 17 checkpoint - F5: reproducible database release and handoff

- **Repository:** <https://github.com/arcticWulf123/infoman1>
- **Folder:** `week17/` on `main`
- **Schema revision:** `wk17-1`
- **Source database:** `infoman1_week17_source` (disposable)
- **Restore target:** `infoman1_week17_restore` (disposable)
- **Application under test:** WEBDEV2 branch `week17`
  (<https://github.com/arcticWulf123/webdev2/tree/week17>)
- **Result:** clean install, 6 SQL UAT scenarios, backup/restore rehearsal and
  application workflow all pass; 0 skipped

Week 17 continues the Week 13-16 domain. It does not replace the schema; it
packages it as a reproducible release and proves that a backup can be restored
into a new, empty database and used by the real application.

---

## 1. Requirements -> artefact -> evidence

| # | Requirement | Artefact | Evidence | Result |
| --- | --- | --- | --- | --- |
| R1 | Reproducible database release | `release/schema.sql`, `seed.sql`, `views.sql`, migration | clean install 6 / 8 / 11, 50,900.00, drift 0.00 | Pass |
| R2 | Execution order documented | `release/execution_order.md` | install log | Pass |
| R3 | Sanitized access control | `release/access_control.sql`, `access_control_maintenance.sql` | `SHOW GRANTS`; no secret in Git | Pass |
| R4 | Setup from submitted material | `setup.md` | fresh DB -> objects -> accounts -> app -> smoke test | Pass |
| R5 | Backup of synthetic source | `backup_restore_rehearsal.ps1` | `evidence/dump_inspection.txt` | Pass |
| R6 | Restore into new empty target | same runner | `evidence/restore_summary.txt` | Pass |
| R7 | Restore verification | counts, rows, view, constraints, grants, app | `evidence/restore_*.txt`, `restore_app_workflow.txt` | Pass |
| R8 | UAT, at least 5 scenarios | `verification.sql`, `report_checks.sql` | `uat.md`, 6 scenarios | Pass |
| R9 | Executed UAT record | `uat.md` | tester, date, actual output, limitations | Pass |
| R10 | Lecture and checkpoint | `lecture.md`, this file | - | Pass |
| R11 | Same names as WEBDEV2 | identical release bundle | diff / checksum note | Pass |
| R12 | No real data or credentials | fictional seed, env-var passwords | repository scan | Pass |

---

## 2. Files

| File | Purpose |
| --- | --- |
| `release/schema.sql` | tables, keys, FK and CHECK constraints, `auth_user` |
| `release/seed.sql` | self-contained fictional 6 / 8 / 11 data |
| `release/views.sql` | `v_employee_salary` with the `drift` column |
| `release/migrations/001_add_salary_changes_employee_changed.sql` | additive composite history index |
| `release/access_control.sql` | runtime/report grants with placeholders |
| `release/access_control_maintenance.sql` | backup/restore grants with placeholders |
| `release/execution_order.md` | install, backup and restore sequence |
| `verification.sql` | 6 database UAT scenarios, all writes rolled back |
| `report_checks.sql` | report-account totals and department grouping |
| `uat_rollback_trigger.sql` | forced failure after the employee insert |
| `setup.md` | reproducible install and restore instructions |
| `restore_report.md` | observed dump/restore rehearsal |
| `uat.md` | executed UAT matrix |
| `lecture.md` | release, least privilege, backup/restore and UAT theory |
| `checkpoint.md` | this file |
| `evidence/` | transcripts, dump inspection, grants, workflow output |

---

## 3. Execution order actually used

```powershell
# Local secrets only.
. "$env:TEMP\opencode\week17-secrets.ps1"
. "$env:TEMP\opencode\week16-secrets.ps1"

# 1. Clean source install (in the WEBDEV2 repository).
cd C:\Users\User\webdev2
.\docs\week17\release_setup.ps1

# 2. Database UAT (in this folder).
cd C:\Users\User\infoman1\week17
# install trigger, run verification.sql as wk17_runtime with --force
# run report_checks.sql as wk17_report
# drop trigger

# 3. Backup/restore rehearsal.
cd C:\Users\User\webdev2
.\docs\week17\backup_restore_rehearsal.ps1

# 4. Application users and workflow on the target.
.\docs\week17\provision_users.ps1 -Database infoman1_week17_restore
# start the jar on 8084 as wk17_restore_runtime
```

The exact commands and expected outputs are in `setup.md`.

---

## 4. Versions actually used

| Component | Version |
| --- | --- |
| MySQL Server | 9.7.2 at `127.0.0.1:3307` |
| `mysql.exe` / `mysqldump.exe` | 9.7.2 |
| Shell | Windows PowerShell 5.1 |
| Spring Boot (application check) | 4.1.1 |
| Hibernate ORM | 7.4.5.Final |
| MySQL Connector/J | 9.7.0 |
| JDK | 26.0.1 |
| OS | Windows |

---

## 5. Test log - actual vs expected

| Area | Expected | Actual | Status |
| --- | --- | --- | --- |
| Clean install counts | 6 / 8 / 11 | 6 / 8 / 11 | Pass |
| Clean install payroll | 50,900.00 | 50,900.00 | Pass |
| Clean install view | 8 rows / drift 0.00 | 8 / 0.00 | Pass |
| UAT-1 create/read | one employee + one HIRE row | id 12, `Q17A`, 1 ledger row | Pass |
| UAT-2 update | title/status changed | `Tester II`, `ON_LEAVE` | Pass |
| After UAT-1/2 rollback | no marker row | 0 | Pass |
| UAT-3 history delete | refused | `ERROR 1451` | Pass |
| UAT-3 HIRE-only delete | ledger-first delete succeeds | 0 rows after delete | Pass |
| UAT-4 report | 9 rows, 55,321.00, drift 0.00 | same | Pass |
| UAT-4 department report | 5 departments | Engineering 4 / 26,221.00; Finance 1 / 5,400.00; HR 1 / 4,800.00; IT 1 / 6,500.00; Sales 2 / 12,400.00 | Pass |
| UAT-5 trigger | row visible before failure | `employee_rows=1` | Pass |
| UAT-5 rollback | 9 employees before and after | 9 / 9 | Pass |
| UAT-6 denials | report base table, runtime UPDATE/DDL denied | `1142` x3 | Pass |
| Final source state | unchanged | 9 / 13 / 55,321.00, 0 markers | Pass |
| Dump inspection | 4 tables, no unsafe clauses | 0 DEFINER / 0 CREATE DATABASE / 0 USE / 0 DROP TABLE | Pass |
| Restore counts | 6 / 9 / 13 / 55,321.00 | same | Pass |
| Restore view | 9 rows, drift 0.00 | same | Pass |
| Restore constraints | 1062 / 3819 / 1452 | same | Pass |
| Restore grants | runtime/report limited | verified for six accounts | Pass |
| App on target | workflow succeeds | `+50 RAISE`, create/delete, drift 0.00 | Pass |

---

## 6. Evidence index

| File | Content |
| --- | --- |
| `evidence/uat-runtime-transcript.txt` | 3 runtime scenarios with actual rows and errors |
| `evidence/uat-report-transcript.txt` | report totals and department grouping |
| `evidence/uat-final-state.txt` | source unchanged after UAT |
| `evidence/privilege-denials.txt` | report base table, runtime UPDATE and DDL denied |
| `evidence/dump_inspection.txt` | dump contains 4 tables, no unsafe clauses |
| `evidence/source_dump_sanitized.sql` | the actual restored dump |
| `evidence/restore_summary.txt` | target counts and selected rows |
| `evidence/restored_grants_and_view.txt` | six accounts and the view definer |
| `evidence/restore_constraint_checks.txt` | 1062 / 3819 / 1452 and unchanged counts |
| `evidence/restore_app_workflow.txt` | app workflow against the restored target |
| `evidence/restored_after_app.txt` | target state after the workflow |

The shared browser UAT is in `webdev2/docs/week17/evidence/browser/`.

---

## 7. Problems found and fixed

| Problem | Cause | Fix |
| --- | --- | --- |
| dump failed on `column_masking_policy` | MySQL 9 dumps masking policies by default | `--skip-masking-policies` |
| restore failed on `LOCK TABLES` | dump locks tables; restore account has no such grant | `--skip-add-locks` |
| source grants disappeared | target reused the source account names and the template revokes first | `wk17_restore_runtime` / `wk17_restore_report` |
| view definer portability | a dump would name the source account | install `views.sql` as the maintainer |

Each item was observed, fixed and re-run. See `restore_report.md` section 5.

---

## 8. Limitations

- Local disposable databases, not a remote server. The commands are the same;
  the connection details would change.
- `--single-transaction` assumes InnoDB tables (true here).
- The report view is not exposed over HTTP; it is checked as the report
  account.
- The UAT trigger is test-only and dropped after the run.
- The 30-minute session timeout is an application concern covered by the
  WEBDEV2 UAT notes.

---

## 9. Dual-course link

WEBDEV2 branch `week17` supplies the application, health check and browser UAT:

- <https://github.com/arcticWulf123/webdev2/tree/week17>
- `docs/week17/setup.md`, `api.md`, `user_guide.md`, `uat.md`, `lecture.md`,
  `checkpoint.md`, `evidence/`

Both repositories use the same schema revision `wk17-1`, the same table and
column names, and the same seed. The restored target is proven with the same
packaged application, so the two submissions describe one release rather than
two unrelated projects.

---

## 10. Change log

| Commit | Change |
| --- | --- |
| `<week17 commit>` | release bundle, verification SQL, UAT trigger, cleanup |
| `<docs commit>` | setup, restore report, UAT, lecture and checkpoint |

The final `main` head is recorded after the docs commit. No force-push was used;
`week13`-`week16` remain in the repository.
