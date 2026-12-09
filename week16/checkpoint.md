# Week 16 checkpoint — F4: a tested, feature-complete database layer

Folder: `week16/` in the INFOMAN1 repository.
Submission link: <https://github.com/arcticWulf123/infoman1/tree/main/week16>

| File | Purpose |
| --- | --- |
| `lecture.md` | constraints vs application rules, transaction boundary, least privilege, EXPLAIN, index trade-off, migration ownership, the cross-layer defect |
| `verification.sql` | the readable runtime-account cases and their expected SQL errors |
| `report_checks.sql` | the report-account view checks with hand-checked totals |
| `migration_add_salary_changes_employee_changed_at.sql` | additive composite index, owned by INFOMAN1 Week 16 |
| `verification.ps1` | the runner: rebuild DB, run cases, read as report, EXPLAIN before/after, cross-layer probe, write evidence |
| `test_matrix.md` | 20 named cases, 41 assertions, requirement → case → evidence map |
| `defects.md` | D19 cross-layer diagnosis, D20 design boundary, D21 message quality, dismissed hypotheses |
| `evidence/` | 11 numbered transcripts plus setup/provision logs |
| `checkpoint.md` | this file |
| `TODO.todo` | build checklist |

**Result:** 41 / 41 assertions pass, 20 named cases, 0 skipped, 0 filtered
(`evidence/00-run-summary.txt`, run 2026-12-09 20:01 +08:00).

The application under test is the WEBDEV2 final project, branch `week16`:
<https://github.com/arcticWulf123/webdev2/tree/week16>, commit `dc0fea5`.
The verification run was captured at `6f848eb`; the only later commit is this
checkpoint's reciprocal link, with no code or test change.
The schema and view are the Week 13 files in that repository; nothing is copied
into this repository. The destructive suite runs on the disposable
`webdev2_week16_test`; a read-only cross-check runs on the real
`infoman1_week8`.

---

## 1. Continuity with F1–F3

This week **continues** the same domain; it does not replace it.

| Earlier asset | Used here as |
| --- | --- |
| `week13/schema.sql`, `week13/view.sql` | the real schema, constraints and `v_employee_salary` under test |
| `week14/transactions.sql` | the create/delete and salary workflows whose transactions are proved |
| Week 15 accounts | the restricted-identity design repeated as `webdev2_test` / `webdev2_report`, and the real `hr_app` / `hr_report` re-read |
| WEBDEV2 `week16` branch | the application layer whose HTTP answer is probed on a database failure |

**New migration:** one additive index,
`idx_salary_changes_employee_changed (employee_id, changed_at)`. No column,
row or result changes. The base schema stays owned by `docs/week13/schema.sql`;
this file is a separate, reviewed migration.

**Difference from Week 15:** Week 15 proved *who* may connect and what they may
touch. Week 16 proves *what the database guarantees when a write fails*, how the
planner behaves at volume, and what the client is told across layers. It uses a
disposable database for the destructive cases because Week 15's rule is that the
real database is read-only for tests.

---

## 2. Execution order

```powershell
# 1. Local secrets only; never committed.
. "$env:TEMP\opencode\week16-secrets.ps1"

# 2. Build the application jar once (the cross-layer probe starts it).
cd C:\Users\User\webdev2
.\mvnw.cmd -B -DskipTests package

# 3. Run everything: rebuild the disposable DB, 20 cases, EXPLAIN, migration,
#    cross-layer probe, evidence. Refuses any database but webdev2_week16_test.
cd C:\Users\User\infoman1\week16
.\verification.ps1
```

The runner stops any process on port 8082 before rebuilding, and throws on the
first failed assertion, so a green summary is meaningful. Re-runs overwrite the
numbered evidence files rather than appending.

The database rebuild is `webdev2/docs/week16/test_db_setup.ps1`: it applies the
real `schema.sql`, `view.sql`, `test_seed.sql`, `rollback_trigger.sql` and the
Week 15 security schema, then creates the two restricted accounts and runs three
privilege smoke checks.

---

## 3. Versions actually used

| Component | Version |
| --- | --- |
| MySQL Server | 9.7.2 at `127.0.0.1:3307` |
| Spring Boot | 4.1.1 |
| Hibernate ORM | 7.4.5.Final |
| MySQL Connector/J | 9.7.0 |
| Java | JDK 26.0.1 |
| Maven Wrapper | 3.9.9 |
| Client | `mysql.exe` (MySQL 9.7), PowerShell 5.1 |
| OS | Windows |

`EXPLAIN` is requested with `FORMAT=TRADITIONAL` because MySQL 9 defaults to a
tree; the traditional columns (`type`, `key`, `rows`, `Extra`) are the ones the
matrix quotes, and `EXPLAIN ANALYZE` supplies actual timing.

---

## 4. Configuration

Credentials are environment variables; nothing secret is in the repository.

| Variable | Purpose |
| --- | --- |
| `MYSQL_ROOT_PASSWORD` | setup and the migration step only |
| `TEST_DB_PASSWORD` | `webdev2_test@localhost` |
| `TEST_REPORT_PASSWORD` | `webdev2_report@localhost` |
| `TEST_DB_URL`, `TEST_DB_USER`, `TEST_DB_NAME` | point the app at the disposable DB |
| `TEST_READER_PASSWORD`, `TEST_MANAGER_PASSWORD` | provision the two application logins for the cross-layer probe |
| `DB_URL`, `DB_USER`, `DB_PASSWORD` | the app's runtime connection (set to the test DB by the runner) |

`spring.jpa.hibernate.ddl-auto` is `validate` for the probe run, so the
application never alters the schema. The committed value in WEBDEV2 remains
`none`.

---

## 5. Database and accounts

| Account | Purpose | Grants |
| --- | --- | --- |
| `root@localhost` | setup, migration | everything |
| `webdev2_test@localhost` | the application | DML on `department` / `employee`; `SELECT, INSERT, DELETE` on `salary_changes` (no `UPDATE`); `SELECT` on `auth_user` |
| `webdev2_report@localhost` | reporting | `SELECT` on `v_employee_salary` only |
| `hr_app@localhost` | real dev DB runtime | as Week 15 |
| `hr_report@localhost` | real dev DB report | `SELECT` on the view only |

Deliberate omissions, each with a reason:

- **No `UPDATE` on `salary_changes`** — the ledger is append-only; history
  cannot be silently rewritten.
- **No view grant for the runtime account** — the application never queries it.
- **No base-table grant for the report account** — the view's definer context
  supplies the join; the report identity stays view-only.
- **No DDL for either limited account** — schema changes are a reviewed
  migration, never an application side effect.

The harness attempts each forbidden operation on a fresh connection and records
`ERROR 1142` / `1044`; a valid read before and after proves the refusal is about
the grant, not a broken login.

---

## 6. The disposable database

| Fact | Value |
| --- | --- |
| Database | `webdev2_week16_test` (name guard refuses anything else) |
| Departments | 6 (Marketing empty) |
| Employees | 8 |
| Ledger rows | 11 (8 `HIRE` + 3 post-hire) |
| Cached payroll | 50,900.00 |
| View rows / drift | 8 / 0.00 |
| Employees with post-hire history | 1, 3, 6 (delete must be refused) |
| Forced-failure trigger | `trg_week16_fail_hire` on `salary_changes`, `amount_change = 999999.99` |

After the committed create and raise: 9 employees, 13 ledger rows, view
current_salary and ledger_total both 55,150.00, drift 0.00. The final cleanup
(`10-final-state.txt`) restores 6 / 8 / 11 and view 8 / drift 0, with the new
index still present.

---

## 7. Requirement → case → evidence

| Requirement | Case | Evidence |
| --- | --- | --- |
| Valid create | C1 | `01-runtime-cases.txt` |
| Valid read through the join/view | C2, C2b | `02-report-view-after-commit.txt` |
| Valid update | C3 | `01-runtime-cases.txt` |
| Valid delete | C4 | `01-runtime-cases.txt` |
| Rejected required input | C5 | `01-runtime-cases.txt` |
| Rejected range/domain input | C6a, C6b | `01-runtime-cases.txt` |
| Duplicate unique value | C7 | `01-runtime-cases.txt` |
| Invalid foreign key | C8 | `01-runtime-cases.txt` |
| Joined/view report with hand-checked totals | C2, C15, C15b | `02-…`, `05-real-database-report.txt` |
| Successful transaction | C1, C11 | `01-…`, `02-…` |
| Rollback after the first write | C12 | `01-runtime-cases.txt` |
| Runtime privilege denial | C13 | `03-runtime-privilege-denials.txt` |
| Report privilege denial | C14 | `04-report-privilege-denials.txt` |
| Missing record / empty result | C10, C2c | `01-…`, `02-…` |
| EXPLAIN interpretation | C16, C18 | `06-explain-before-index.txt`, `08-explain-after-index.txt` |
| Index trade-off | C18 | `08-…`, `lecture.md` §5 |
| Migration ownership | C17 | `07-migration-applied.txt` |
| Cross-layer defect diagnosis | C19 | `09-cross-layer-500.txt` |
| Final state restored | C20 | `10-final-state.txt` |

The service-only numeric rules (`salary > 0`, a deduction may not cross zero, a
zero change is refused) are proved by WEBDEV2's `EmployeeServiceTest`; C10b
shows the database accepts a negative ledger row and relies on the application
plus the view's `drift` column. The matrix does not claim a database rule that
does not exist.

---

## 8. Test log — actual versus expected

| Area | Expected | Actual | Status |
| --- | --- | --- | --- |
| Seed baseline | 6 / 8 / 11, payroll 50,900.00 | 6 / 8 / 11, 50,900.00 | Pass |
| Create + commit | employee + `HIRE` row, drift 0 | 4,250.00, 2 rows, drift 0.00 | Pass |
| Report read on a second identity | 9 rows, 55,150.00 both sides | 9 rows, 55,150.00, drift 0.00 | Pass |
| Required field | `ERROR 1364` | `Field 'salary' doesn't have a default value` | Pass |
| Check constraints | `ERROR 3819` | named `chk_employee_status`, `chk_salary_changes_reason` | Pass |
| Unique key | `ERROR 1062` | `Duplicate entry 'E1001'` | Pass |
| Foreign keys | `ERROR 1452` / `1451` | child and parent refusals | Pass |
| Rollback after first write | `ERROR 1644`, `employee_rows=1`, 0 rows after | exact message; both tables 0 | Pass |
| Runtime denials | 4 × `1142`/`1044` | view, CREATE, ALTER, ledger UPDATE denied | Pass |
| Report denials | 3 × `1142`/`1044` | base tables and INSERT denied | Pass |
| Real DB view | 15 rows, 1,131,000.00 both sides | 15, 1,131,000.00, drift 0.00 | Pass |
| Real DB hand-check | employee 2 = 126,050 + 5,000 | 131,050.00, 2 changes, drift 0.00 | Pass |
| Plan before the index | `Using filesort`, ~40.7 ms | `Using filesort`, 40.7 ms | Pass |
| Plan after the index | composite key, backward scan, no filesort | `Backward index scan`, 5.4 ms | Pass |
| Migration applied | index in order `(employee_id, changed_at)` | exact order confirmed | Pass |
| Cross-layer failure | HTTP 500, nothing written | 500 generic; post-state 0 / 8 / 11 | Pass |
| Duplicate contrast | HTTP 409 | 409 with the duplicate message | Pass |
| Final state | 6 / 8 / 11, view 8 / drift 0 | exact; index retained | Pass |

Raw output: `evidence/00-run-summary.txt` and the numbered files.

---

## 9. Evidence index

| File | Content |
| --- | --- |
| `00-run-summary.txt` | the 41 PASS lines, timestamp, evidence file list |
| `01-runtime-cases.txt` | the runtime transaction transcript; the expected `ERROR` lines and the counts after each rejection |
| `02-report-view-after-commit.txt` | the committed rows read by `webdev2_report`; per-department and whole-view totals |
| `03-runtime-privilege-denials.txt` | the runtime account's four refusals with control reads |
| `04-report-privilege-denials.txt` | the report account's three refusals with control reads |
| `05-real-database-report.txt` | the real `infoman1_week8`, read-only as `hr_report` / `hr_app` |
| `06-explain-before-index.txt` | `SHOW INDEX`, traditional plan and `EXPLAIN ANALYZE` before the migration |
| `07-migration-applied.txt` | the run as `root`, `SHOW INDEX` and `SHOW CREATE TABLE` after |
| `08-explain-after-index.txt` | the same query after the migration, plus timing |
| `09-cross-layer-500.txt` | the API 500, the duplicate 409 contrast, the direct SQL error and the post-state |
| `10-final-state.txt` | counts, index definition and view totals after cleanup |
| `logs/test-db-setup.txt` | the disposable DB rebuild transcript |
| `logs/provision.log` | the BCrypt provisioning of the two application logins |

No transcript contains a password, session cookie or CSRF token. The application
is stopped at the end of the run.

---

## 10. Known issues and limitations

1. **D19 — a non-integrity database rejection becomes an opaque `500`.** The
   rollback is correct; the API answer is not. A narrow `DataAccessException`
   handler with a logged SQLSTATE and a safe `409`/`503` is proposed in
   `defects.md`. Not patched in this branch.
2. **D20 — `salary = SUM(ledger)` is an application invariant.** The database
   permits drift; the view detects it and the grant set keeps the ledger
   append-only. Any direct repair must update both sides and re-check `drift`.
3. **D21 — the integrity handler labels every member of the family a
   duplicate.** Correct for `1062`, misleading for FK/CHECK/not-null. Normal
   paths validate first, so it is latent.
4. **One MySQL version and one machine.** `ALGORITHM=INPLACE, LOCK=NONE` is
   documented but not tested against an older server.
5. **The rollback trigger is a test instrument.** It exists only in the
   disposable database; production has no such trigger.
6. **The index measurement is synthetic at the row level.** 20,001 ledger rows
   for one demo employee make the plan representative; the seed's 11 rows are
   too small to show the difference.
7. **The real-database check is read-only by design.** All destructive cases run
   on the disposable copy.
8. **Moodle submission is manual.** The branch URL is ready; the assignment
   upload is the only step this runner cannot do.

---

## 11. Change log

| Change | Reason |
| --- | --- |
| Added `week16/verification.sql` | readable, named runtime-account cases with expected SQL errors |
| Added `week16/report_checks.sql` | prove durability through a different identity and hand-check totals |
| Added `week16/verification.ps1` | reproducible end-to-end run: rebuild, cases, privileges, real DB, EXPLAIN, migration, cross-layer probe, evidence |
| Added `migration_add_salary_changes_employee_changed_at.sql` | additive composite index for the history query; `INPLACE` / `LOCK=NONE`; one-line rollback |
| Added `week16/lecture.md` | constraints vs app rules, transaction proof, least privilege, plan reading, index trade-off, migration ownership, D19 |
| Added `week16/test_matrix.md` | 20 named cases, 41 assertions, requirement → evidence map |
| Added `week16/defects.md` | D19 root cause and proposed patch, D20 boundary, D21 latent message issue, dismissed hypotheses |
| Captured `evidence/00`–`10` and `logs/` | every required proof plus the setup/provision transcripts |
| Cross-linked WEBDEV2 `week16` | dual-course submission must point at the Week 16 application |

---

## 12. Submission checklist

- [x] `lecture.md` — constraints, transactions, privileges, EXPLAIN, index trade-off, migration ownership, cross-layer defect
- [x] `test_matrix.md` — 12+ named cases (20), honest assertion count
- [x] `verification.sql`, `report_checks.sql` — readable case definitions
- [x] `verification.ps1` — one command reproduces every result
- [x] `defects.md` — D19 diagnosis with a proposed fix and regression test
- [x] `checkpoint.md` — setup, versions, config, evidence table, known issues, change log
- [x] `evidence/00`–`10` — every required proof, from the right identity
- [x] Real schema, view, transactions and restricted accounts reused; read-only cross-check on `infoman1_week8`
- [x] Disposable database only; name guard; no live/personal data
- [x] No secrets in the repository, evidence or logs
- [x] Final state restored; application stopped
- [x] Commit and push to `main`
- [ ] Submit `.../tree/main/week16` to the INFOMAN1 Moodle assignment
