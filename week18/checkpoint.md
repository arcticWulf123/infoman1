# Week 18 checkpoint - database handoff and final evidence

- **Repository:** <https://github.com/arcticWulf123/infoman1>
- **Branch:** `main`, folder `week18/`
- **Database release:** `week17/release/` (unchanged, revision `wk17-1`)
- **Source schema:** `infoman1_week17_source`
- **Restore schema:** `infoman1_week17_restore`
- **Application half:** <https://github.com/arcticWulf123/webdev2/tree/finals>
- **Result:** all checks pass - release counts, view and drift, savepoint
  sequence, privilege denials, restored copy with reinstalled view and grants.

Week 18 adds no new SQL objects. It adds the handoff documents and re-verifies the
release against the final application.

---

## 1. Requirements -> artefact -> evidence

| # | Requirement | Artefact | Evidence | Result |
| --- | --- | --- | --- | --- |
| D1 | ERD and keys | `week17/release/schema.sql` | `evidence/schema-inventory.txt` (columns, FKs) | Pass |
| D2 | Normalization to 3NF | `lecture.md` section 2 | schema inventory; no duplicated department names | Pass |
| D3 | Join view and report | `week17/release/views.sql`, `week17/report_checks.sql` | `evidence/report-transcript.txt` | Pass |
| D4 | Savepoint | `week14/transactions.sql`, local `savepoint.sql` | `evidence/savepoint-transcript.txt` | Pass |
| D5 | Grant and revoke | `week17/release/access_control.sql` | `evidence/privilege-denials.txt` | Pass |
| D6 | Backup and restore | `week17/release/execution_order.md`, rehearsal script in the application repo | `evidence/restore-verification.txt` | Pass |
| D7 | Handoff | `../week17/release/`, `lecture.md` section 8 | `checkpoint.md` (this file) | Pass |
| D8 | Same objects as the application | shared `wk17-1` | `evidence/schema-inventory.txt` vs `webdev2` entities | Pass |
| D9 | No secrets committed | placeholder templates | no password value in any tracked file | Pass |
| D10 | Fictional data | `week17/release/seed.sql` | seed content review | Pass |

---

## 2. Files added in Week 18

| File | Contents |
| --- | --- |
| `week18/submission.md` | links, Part B video index, requirement map, four verification commands |
| `week18/lecture.md` | model, normalization, invariant and view, transactions, privileges, restore, handoff |
| `week18/checkpoint.md` | this file |
| `week18/evidence/schema-inventory.txt` | columns, types, foreign keys, ledger definition |
| `week18/evidence/release-counts.txt` | 6 / 8 / 11 / 50,900.00, view 8, drift 0.00 |
| `week18/evidence/report-transcript.txt` | report-account view totals and department rollup |
| `week18/evidence/savepoint-transcript.txt` | partial rollback versus full rollback |
| `week18/evidence/privilege-denials.txt` | grants plus `ERROR 1142` refusals |
| `week18/evidence/restore-verification.txt` | restored copy, its view, its restricted accounts |

---

## 3. Commands actually used

```text
# 1. clean source install (in the webdev2 repository)
.\docs\week17\release_setup.ps1

# 2. counts, as the runtime account and as the report account
mysql -u wk17_runtime infoman1_week17_source -e "..."
mysql -u wk17_report  infoman1_week17_source -e "SELECT ... FROM v_employee_salary;"

# 3. report file, as the report account
Get-Content -Raw week17\report_checks.sql | mysql -u wk17_report --table infoman1_week17_source

# 4. savepoint demo, all writes rolled back
Get-Content -Raw savepoint.sql | mysql -u wk17_runtime --table infoman1_week17_source

# 5. denials, as the restricted accounts
mysql -u wk17_runtime infoman1_week17_source -e "UPDATE salary_changes SET amount_change = 0 WHERE id = 1;"
mysql -u wk17_report  infoman1_week17_source -e "SELECT COUNT(*) FROM employee;"

# 6. restore verification, through the restored accounts
mysql -u wk17_restore_report --table infoman1_week17_restore -e "SELECT ... FROM v_employee_salary;"
```

Passwords were supplied through environment variables loaded at shell start, never
typed on the command line and never committed.

---

## 4. Versions used

| Item | Version |
| --- | --- |
| MySQL Server | 9.7.2 |
| Client tools | `mysql.exe`, `mysqldump.exe` 9.7 |
| Shell | Windows PowerShell 5.1 |
| Application | Spring Boot 4.1.1, packaged jar, port 8083 |
| Schema revision | `wk17-1` |

---

## 5. Test log - expected versus actual

| Check | Expected | Actual | Result |
| --- | --- | --- | --- |
| Release counts | 6 / 8 / 11 / 50,900.00 | 6 / 8 / 11 / 50,900.00 | Pass |
| View totals | 8 rows, 50,900.00, drift 0.00 | 8 / 50,900.00 / 0.00 | Pass |
| Department rollup | 5 departments, Marketing absent | Engineering 21,800.00; Finance 5,400.00; HR 4,800.00; IT 6,500.00; Sales 12,400.00 | Pass |
| Savepoint baseline | 7500.00 / 2 rows / drift 0.00 | 7500.00 / 2 / 0.00 | Pass |
| Both pairs in transaction | 8000.00 / 4 rows / drift 0.00 | 8000.00 / 4 / 0.00 | Pass |
| After `ROLLBACK TO SAVEPOINT` | 7700.00 / 3 rows / drift 0.00 | 7700.00 / 3 / 0.00 | Pass |
| After full `ROLLBACK` | 7500.00 / 2 rows / drift 0.00 | 7500.00 / 2 / 0.00 | Pass |
| Runtime ledger rewrite | `ERROR 1142` | `ERROR 1142` | Pass |
| Runtime DDL | `ERROR 1142` | `ERROR 1142` | Pass |
| Report base-table read | `ERROR 1142` | `ERROR 1142` | Pass |
| Restored counts | 6 / 8 / 11 / 50,900.00 | same | Pass |
| Restored view | 8 rows, drift 0.00 | 8 / 50,900.00 / 0.00 | Pass |
| Restored runtime ledger rewrite | `ERROR 1142` | `ERROR 1142` | Pass |
| Restored report base-table read | `ERROR 1142` | `ERROR 1142` | Pass |

---

## 6. Evidence index

| File | What it shows |
| --- | --- |
| `evidence/schema-inventory.txt` | tables, column types, foreign keys, ledger definition |
| `evidence/release-counts.txt` | base-table counts and the view's own consistency column |
| `evidence/report-transcript.txt` | report-account totals and department rollup |
| `evidence/savepoint-transcript.txt` | four-step savepoint sequence |
| `evidence/privilege-denials.txt` | grants and the `ERROR 1142` refusals |
| `evidence/restore-verification.txt` | restored copy usable through its own accounts |
| `week17/evidence/` | Week 17 UAT and backup/restore transcripts, still valid |

---

## 7. Problems found and fixed

| # | Problem | Cause | Fix |
| --- | --- | --- | --- |
| P1 | Restoring silently stripped the source grants | grant template starts with `REVOKE ALL`; target reused source account names | one account pair per installed database |
| P2 | Dump could carry a source-specific `DEFINER` | `mysqldump` writes the view's definer | view is installed from `views.sql`; any `DEFINER=` line is stripped and asserted absent |
| P3 | View reported `drift 7,000.00` after a rehearsal | an administrative `UPDATE` zeroed a ledger row | seed value restored; drift column reported the break correctly |
| P4 | Restore script asserts post-UAT counts | written to run after the UAT created `W17A` | documented; clean-source restore verified separately |

P1 and P3 both came from running real procedures rather than describing them.

---

## 8. Limitations

- No replication, failover or off-site backup. Recovery depends on the dump
  procedure, not on infrastructure.
- The restore rehearsal is a manual, documented procedure with no schedule.
- Append-only is enforced by grants; a superuser could still rewrite the ledger.
- `drift` detects an inconsistency but does not repair it.
- `CHECK` constraints cover status and reason; richer rules live in the application.
- The report view is not exposed over HTTP.

---

## 9. Dual-course link

The application half is `webdev2` branch `finals`. It connects as `wk17_runtime`,
reads and writes these exact tables, and depends on the append-only ledger and the
`409` behaviour when the database refuses a write. The database half supplies the
installable SQL, the privilege model and the restore proof. Neither half is
meaningful without the other.

---

## 10. Change log

| Date | Change |
| --- | --- |
| 2026-12-11 | Week 18 folder created: handoff documents and re-verification transcripts |
| 2026-12-11 | Ledger row repaired to its seed value; view drift returned to 0.00 |
| 2026-12-11 | Restore target rebuilt from a sanitized dump and verified through its own accounts |
