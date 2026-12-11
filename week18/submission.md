# Week 18 submission - database release and handoff

This folder is the INFOMAN1 half of the Week 18 deliverable. The database is
installed from versioned SQL, exercised as three restricted accounts, damaged and
rolled back on purpose, backed up, and restored into an empty target.

| Item | Value |
| --- | --- |
| Repository | <https://github.com/arcticWulf123/infoman1> |
| Branch | `main`, folder `week18/` |
| Application half | <https://github.com/arcticWulf123/webdev2/tree/finals> |
| Video | <https://youtu.be/RViBOFYopMA> - "WEBDEVINFOMAN FINAL DEMO", unlisted, 17:36 |
| Database | MySQL 9.7.2 at `127.0.0.1:3307` |
| Source schema | `infoman1_week17_source`, revision `wk17-1` |
| Restore schema | `infoman1_week17_restore` |
| Release install | `week17/release/` - schema, seed, view, grants, migration |
| Verified contents | 6 departments, 8 employees, 11 ledger rows, payroll 50,900.00, drift 0.00 |

Part A of the video shows the application. This folder indexes Part B, which shows
the database from the maintainer's side.

---

## 1. What is in this folder

| File | Purpose |
| --- | --- |
| `submission.md` | this file: links, video index, requirement map, verification steps |
| `lecture.md` | the database narrative: model, invariant, transactions, privileges, restore |
| `checkpoint.md` | requirement-to-evidence table, commands used, problems found, limitations |
| `setup.md` | clean-install, smoke-test, and safe restore instructions for the final release |
| `test_matrix.md` | executed final tests, results, and evidence locations |
| `readiness.md` | administrative repository, video, manifest, and ownership audit |
| `release/` | frozen final schema, seed, view, migration, and sanitized access-control templates |
| `evidence/` | terminal transcripts from the final run |

`release/` is the frozen Week 18 copy of the reviewed `wk17-1` files. The
Week 17 originals remain at [`../week17/release/`](../week17/release/) for
traceability:

| File | Contents |
| --- | --- |
| `schema.sql` | four tables, keys, `CHECK` constraints, indexes |
| `migrations/001_add_salary_changes_employee_changed.sql` | additive composite history index |
| `seed.sql` | fictional 6 / 8 / 11 dataset |
| `views.sql` | `v_employee_salary`, the report view |
| `access_control.sql` | sanitized runtime and report grant template |
| `access_control_maintenance.sql` | sanitized backup and restore grant template |
| `execution_order.md` | why the install order is what it is |

---

## 2. Video chapter index - Part B

| Time | Chapter |
| --- | --- |
| 11:00 | Database overview: what this half proves |
| 11:30 | ERD, keys, constraints and normalization |
| 12:30 | Join view and department report, drift 0.00 |
| 13:30 | Savepoint: partial rollback versus full rollback |
| 14:45 | Least privilege: grants and `ERROR 1142` denials |
| 16:00 | Backup, sanitized dump and restore into an empty target |
| 17:00 | Handoff checklist and limitations |

Part B starts at 11:00 in the 17:36 cut and ends at 17:36. The marks are
approximate chapter starts for this cut, so a chapter may begin a few seconds
before or after its mark. Part A of the same video is indexed in
`webdev2/docs/week18/submission.md` section 2.

---

## 3. Requirement coverage

| # | Requirement | Where it is proven | Result |
| --- | --- | --- | --- |
| D1 | ERD and keys | `evidence/schema-inventory.txt`, `lecture.md` sections 2-3 | Pass |
| D2 | Normalization to 3NF | `lecture.md` section 3 | Pass |
| D3 | Join view and report | `evidence/report-transcript.txt`, `lecture.md` section 4 | Pass |
| D4 | Savepoint evidence | `evidence/savepoint-transcript.txt`, `lecture.md` section 5 | Pass |
| D5 | Privilege grant and revoke | `evidence/privilege-denials.txt`, `lecture.md` section 6 | Pass |
| D6 | Backup and restore recovery | `evidence/restore-verification.txt`, `lecture.md` section 7 | Pass |
| D7 | Handoff documentation | `checkpoint.md`, `../week17/release/execution_order.md` | Pass |
| D8 | Same objects as the application | `evidence/schema-inventory.txt` matches `webdev2` entities | Pass |
| D9 | No secrets committed | placeholder grants, passwords supplied at run time | Pass |
| D10 | Fictional data only | `../week17/release/seed.sql` | Pass |

---

## 4. How to verify in five minutes

1. **Install the source database** from the application repository:

```powershell
cd C:\Users\User\webdev2
. "$env:TEMP\opencode\week17-secrets.ps1"
. "$env:TEMP\opencode\week16-secrets.ps1"
.\docs\week17\release_setup.ps1
```

Expected: `6 / 8 / 11 / 50,900.00`.

2. **Check the view as the report account** (it can read nothing else):

```powershell
$env:MYSQL_PWD = $env:WK17_REPORT_PASSWORD
& "C:\Program Files\MySQL\MySQL Server 9.7\bin\mysql.exe" -h 127.0.0.1 -P 3307 `
    -u wk17_report --table infoman1_week17_source `
    -e "SELECT COUNT(*) AS rows_, ROUND(SUM(current_salary),2) AS payroll, ROUND(SUM(drift),2) AS drift FROM v_employee_salary;"
Remove-Item Env:\MYSQL_PWD
```

Expected: `8 | 50900.00 | 0.00`.

3. **Prove least privilege**, still as the runtime account:

```powershell
$env:MYSQL_PWD = $env:WK17_RUNTIME_PASSWORD
& "C:\Program Files\MySQL\MySQL Server 9.7\bin\mysql.exe" -h 127.0.0.1 -P 3307 `
    -u wk17_runtime infoman1_week17_source `
    -e "UPDATE salary_changes SET amount_change = 0 WHERE id = 1;"
Remove-Item Env:\MYSQL_PWD
```

Expected: `ERROR 1142 (42000): UPDATE command denied ...`. That error is success.

4. **Check the restored copy** through its own accounts:

```powershell
$env:MYSQL_PWD = $env:WK17_REPORT_PASSWORD
& "C:\Program Files\MySQL\MySQL Server 9.7\bin\mysql.exe" -h 127.0.0.1 -P 3307 `
    -u wk17_restore_report --table infoman1_week17_restore `
    -e "SELECT COUNT(*) AS rows_, ROUND(SUM(current_salary),2) AS payroll, ROUND(SUM(drift),2) AS drift FROM v_employee_salary;"
Remove-Item Env:\MYSQL_PWD
```

Expected: `8 | 50900.00 | 0.00`.

Everything else in this folder explains why those four commands are the right
ones.

---

## 5. Problems found and fixed

| # | Problem | Cause | Fix |
| --- | --- | --- | --- |
| P1 | Restore rehearsal silently stripped the source grants | the grant template starts with `REVOKE ALL`; the target reused the source account names | one account pair per installed database: `wk17_runtime` / `wk17_restore_runtime` |
| P2 | Sanitized dump could carry a source-specific `DEFINER` | `mysqldump` of a view keeps its definer | the view is not dumped; `views.sql` installs it under the maintainer's identity, and any `DEFINER=` line is stripped and asserted absent |
| P3 | A ledger row was zeroed during a rehearsal, so the view reported drift `7,000.00` | an administrative `UPDATE` was run where a read was intended | the seed value was restored; the drift column reported the break correctly, which is exactly its job |
| P4 | Restore script asserts post-UAT counts | the script was written to run after the UAT created `W17A` | documented; a clean-source restore is verified with the queries in `evidence/restore-verification.txt` |

P1 is the most useful answer in a defense: it is a real bug that only appears when
two environments exist at the same time.

---

## 6. Limitations

- One MySQL instance, one machine. No replication, no failover, no off-site copy.
- The restore rehearsal is a procedure, not a schedule. There is no retention
  policy and no automated backup job.
- `drift` detects a broken cached total; it does not repair it. Repair is a
  deliberate new ledger row, not an automatic correction.
- The ledger is append-only by grant, not by trigger. A superuser could still
  rewrite it, which is why the application never connects as one.
- The report view is not exposed over HTTP; it is verified as the report account.
- Concurrency is covered by a pessimistic row lock in the application, not by
  database-level versioning.

---

## 7. Dual-course link

The application in `webdev2` branch `finals` reads this exact schema revision
(`wk17-1`) and the same table and view names. The database half supplies the
installable SQL, the privilege model and the restore proof; the application half
supplies the workflow that depends on them.
