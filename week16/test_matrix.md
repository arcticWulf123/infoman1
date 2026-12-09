# Week 16 test matrix — F4

**Result:** 20 named cases, 41 assertions, all passing, 0 skipped, 0 filtered.
**Runner:** `verification.ps1` → `00-run-summary.txt` (41 / 41).
**Case definitions:** `verification.sql`, `report_checks.sql`.
**Database:** disposable `webdev2_week16_test`; read-only cross-check on the real
`infoman1_week8`.

Every row below maps to a real command and a saved transcript. A case is counted
once even when it needs several assertions (for example a status message plus a
second-connection read); the assertion count is reported separately so the
numbers are not padded.

---

## 0. Required deliverables → cases

| Required item | Covered by | Evidence |
| --- | --- | --- |
| Valid create | C1 | `01-runtime-cases.txt` |
| Valid read (joined/view) | C2 | `02-report-view-after-commit.txt` |
| Valid update | C3 | `01-runtime-cases.txt` |
| Valid delete | C4 | `01-runtime-cases.txt` |
| Rejected required input | C5 | `01-runtime-cases.txt` |
| Rejected range / domain input | C6a, C6b | `01-runtime-cases.txt` |
| Duplicate unique value | C7 | `01-runtime-cases.txt` |
| Invalid foreign key | C8 | `01-runtime-cases.txt` |
| Joined/view report with hand-checked totals | C2, C15 | `02-…`, `05-real-database-report.txt` |
| Successful transaction | C1, C11 | `01-…`, `02-…` |
| Rollback after the first write | C12 | `01-runtime-cases.txt` |
| Runtime privilege denial | C13 | `03-runtime-privilege-denials.txt` |
| Report privilege denial | C14 | `04-report-privilege-denials.txt` |
| Missing record / empty result | C10, C2c | `01-…`, `02-…` |
| EXPLAIN interpretation | C16, C18 | `06-…`, `08-…` |
| Index trade-off | C18 | `08-…` + `lecture.md` §5 |
| Migration ownership | C17 | `07-migration-applied.txt` |
| Cross-layer defect diagnosis | C19 | `09-cross-layer-500.txt` |
| Final state restored | C20 | `10-final-state.txt` |

The numeric range rules from the service (`salary > 0`, a deduction may not take
the salary below zero, a zero change is refused) are **not** database
constraints. They are proved in WEBDEV2's `EmployeeServiceTest` (S4, S5), and
C10b deliberately shows the database accepts a negative ledger row. This matrix
does not pretend the DB enforces a rule it does not.

---

## 1. Environment

| Component | Version / value |
| --- | --- |
| MySQL Server | 9.7.2 at `127.0.0.1:3307` |
| Schema | real `docs/week13/schema.sql` from WEBDEV2 `week16` |
| View | real `docs/week13/view.sql` (`v_employee_salary`) |
| Runtime account | `webdev2_test@localhost` |
| Report account | `webdev2_report@localhost` |
| Real dev DB accounts | `hr_app@localhost`, `hr_report@localhost` |
| App under test | WEBDEV2 `week16`, Spring Boot 4.1.1 / Security 7.1.1 |
| Client | `mysql.exe` (MySQL 9.7), PowerShell 5.1 |

The disposable database is rebuilt by
`webdev2/docs/week16/test_db_setup.ps1` before every run. It refuses a name
other than `webdev2_week16_test`. The seed is fictional and hand-checkable:

| Fact | Value |
| --- | --- |
| departments | 6 (Marketing has none) |
| employees | 8 |
| ledger rows | 11 (8 `HIRE` + 3 post-hire) |
| cached payroll | 50,900.00 |
| view rows / drift | 8 / 0.00 |
| post-hire history | employees 1, 3, 6 (delete must be refused) |

---

## 2. Runtime cases (`webdev2_test`)

| # | Case | Action | Expected | Assertion | Result |
| --- | --- | --- | --- | --- | --- |
| C1 | Valid create, two writes, one commit | `INSERT employee` then `INSERT salary_changes` (`HIRE 4000.00`) in one transaction, `COMMIT` | employee 4000.00, 1 ledger row, ledger 4000.00, drift 0.00 | `C1` | Pass |
| C3 | Valid update | `UPDATE salary + 250.00` then append `RAISE 250.00` in one transaction | salary 4250.00, 2 ledger rows, ledger 4250.00, drift 0.00 | `C3` | Pass |
| C4 | Valid delete, child first | insert a candidate with one `HIRE`, `DELETE salary_changes`, `DELETE employee` | both `ROW_COUNT()` = 1, no candidate remains | `C4` | Pass |
| C5 | Rejected required input | insert an employee without `salary` | `ERROR 1364`; 0 rows for `C16R1` | `C5` | Pass |
| C6a | Rejected domain input — status | `status = 'RETIRED'` | `ERROR 3819` on `chk_employee_status`; 0 rows | `C6a` | Pass |
| C6b | Rejected domain input — reason | `reason = 'GIFT'` | `ERROR 3819` on `chk_salary_changes_reason`; 0 rows | `C6b` | Pass |
| C7 | Duplicate unique value | insert `emp_code = 'E1001'` again | `ERROR 1062`; exactly the seed row remains | `C7e`, `C7` | Pass |
| C8 | Invalid foreign key | insert employee with `department_id = 999` | `ERROR 1452`; 0 rows | `C8` | Pass |
| C9 | FK blocks a parent delete | `DELETE employee id = 1` while ledger rows exist | `ERROR 1451`; employee 1 survives | `C9e`, `C9` | Pass |
| C10 | Missing record / empty result | `SELECT WHERE id = -1`; `UPDATE`/`DELETE WHERE id = -1`; Marketing count | 0 rows and `ROW_COUNT()` 0, not an error | transcript | Pass |
| C10b | The invariant is app-level | insert `-100.00 DEDUCTION` inside a transaction | DB accepts it; drift becomes 100.00; `ROLLBACK` restores 0.00 | transcript | Pass |
| C12 | Rollback after the first write | employee insert succeeds, ledger insert hits the trigger, `ROLLBACK` | `ERROR 1644` with `employee_rows=1`; both tables 0 rows after | `C12e`, `C12t`, `C12` | Pass |
| C-state | State after the runtime cases | counts | 6 departments, 9 employees, 13 ledger rows | `C-state` | Pass |

The line numbers in `01-runtime-cases.txt` are shown with each `ERROR`, so the
expected failure can be matched to the exact statement.

---

## 3. Read-back as the report identity

| # | Case | Action | Expected | Assertion | Result |
| --- | --- | --- | --- | --- | --- |
| C2 | Whole view after the commit | `webdev2_report` reads `v_employee_salary` on a different connection | 9 rows, 55,150.00 salary, 55,150.00 ledger, drift 0.00 | `C2` | Pass |
| C2b | The new employee through the join | filter `employee = 'Vera Valid'` | 4,250.00, 2 changes, 4,250.00 ledger, 0.00 drift | `C2b` | Pass |
| C2c | Empty result | filter `department = 'Marketing'` | 0 rows | `C2c` | Pass |
| C11 | Successful multi-write transaction is durable across identities | C1's commit read by `webdev2_report` | the committed row is visible without a same-session cache | `C2`, `C2b` | Pass |

Why a different account: a `SELECT` in the writer's own session can be served
from the first-level cache or see uncommitted state. `webdev2_report` has a
different connection and identity, so the row proves a durable `COMMIT`.

---

## 4. Privilege boundaries

### Runtime account (`webdev2_test`)

| # | Attempt | Expected | Assertion | Result |
| --- | --- | --- | --- | --- |
| C13a | `SELECT` on `v_employee_salary` | `ERROR 1142` | `P-SELECT on the report view` | Pass |
| C13b | `CREATE TABLE` | `ERROR 1142` | `P-CREATE TABLE` | Pass |
| C13c | `ALTER TABLE employee` | `ERROR 1142` | `P-ALTER TABLE` | Pass |
| C13d | `UPDATE salary_changes` | `ERROR 1142` | `P-UPDATE the append-only ledger` | Pass |
| — | valid read before and after each denial | works | control checks | Pass |

### Report account (`webdev2_report`)

| # | Attempt | Expected | Assertion | Result |
| --- | --- | --- | --- | --- |
| C14a | `SELECT` on `employee` | `ERROR 1142` | `R-SELECT on employee` | Pass |
| C14b | `SELECT` on `salary_changes` | `ERROR 1142` | `R-SELECT on salary_changes` | Pass |
| C14c | `INSERT` into `department` | `ERROR 1142` | `R-INSERT into department` | Pass |
| — | valid read of the view before and after | works | control checks | Pass |

Each attempt is a fresh connection and the valid control read proves the login
itself is fine, so the refusal is about the grant.

---

## 5. The real development database (read-only)

| # | Case | Action | Expected | Assertion | Result |
| --- | --- | --- | --- | --- | --- |
| C15 | Whole view reconciles | `hr_report` reads the real `infoman1_week8` view | 15 rows, 1,131,000.00 salary, 1,131,000.00 ledger, drift 0.00 | `C15` | Pass |
| C15b | Hand-checked employee | employee 2 row from the view + ledger rows as `hr_app` | 131,050.00 = 126,050.00 `HIRE` + 5,000.00 `RAISE`, 2 changes, drift 0.00 | `C15b` | Pass |
| C15c | Base counts | `hr_app` count of the three tables | 7 departments, 15 employees, 20 ledger rows | `C15c` | Pass |

No statement in this section writes to `infoman1_week8`.

---

## 6. Query plan and migration

| # | Case | Action | Expected | Assertion | Result |
| --- | --- | --- | --- | --- | --- |
| C16 | History plan before the index | 20,001 rows for one demo employee; `EXPLAIN FORMAT=TRADITIONAL` + `EXPLAIN ANALYZE` | key `idx_salary_changes_employee`, `Extra: Using filesort`; about 40.7 ms | `X0`, `X1` | Pass |
| C17 | Additive migration applied | run the migration as `root` | index `(employee_id, changed_at)` exists in that order | `X2` | Pass |
| C18 | History plan after the index | the same query | key `idx_salary_changes_employee_changed`, `Extra: Backward index scan`, no filesort; about 5.4 ms | `X3`, `X3a`, `X3b` | Pass |
| C20 | Cleanup and final state | delete the demo/test rows, child first | 6 departments, 8 employees, 11 ledger rows, view 8 / drift 0; the index remains | `F1`, `F2` | Pass |

The measured comparison is a table in `lecture.md` §5; the raw plans are
`06-explain-before-index.txt` and `08-explain-after-index.txt`.

Migration ownership: the base schema stays `docs/week13/schema.sql`; the index is
`migration_add_salary_changes_employee_changed_at.sql` in this folder, applied
by a DBA/CI step. Hibernate's `ddl-auto=none` means the application never alters
the schema. `07-migration-applied.txt` contains `SHOW INDEX` and `SHOW CREATE
TABLE` after the change.

---

## 7. Cross-layer case

| # | Case | Action | Expected | Assertion | Result |
| --- | --- | --- | --- | --- | --- |
| C19 | Database rejection vs API answer | POST an employee whose `HIRE` amount hits the trigger; also POST a duplicate code | trigger: HTTP 500, nothing written; duplicate: HTTP 409; direct SQL shows `ERROR 1644 ... employee_rows=1`; post-state `0|8|11` | `C18`, `C18b`, `C18c`, `C18d` | Pass |

The data outcome is correct in both paths (nothing is written). The defect is
the **answer**: the integrity family gets a useful `409`, a user-defined
`SIGNAL` gets a generic `500`. Full analysis and the proposed fix are in
`defects.md` (D19).

---

## 8. Honest counting

| Group | Cases | Assertions |
| --- | --- | --- |
| Runtime CRUD, constraints, transaction | 12 | 20 |
| Report read-back | 4 | 3 |
| Privileges | 2 (7 attempts) | 7 |
| Real database | 3 | 3 |
| Plan / migration / cleanup | 4 | 6 |
| Cross-layer | 1 | 4 |
| Baseline | 1 | 1 |
| **Total** | **20 named cases** | **41 assertions** |

No case is disabled, skipped, filtered, or marked expected-failure. The expected
**SQL errors** in C5–C9 and C12 are the subject of those cases; the assertion
after each one proves nothing was written.

---

## 9. Reproduce

```powershell
. "$env:TEMP\opencode\week16-secrets.ps1"
cd C:\Users\User\webdev2
.\mvnw.cmd -B -DskipTests package
cd C:\Users\User\infoman1\week16
.\verification.ps1
```

The runner rebuilds the disposable database, runs all cases, applies the
migration as `root`, starts the application for the cross-layer probe, and
writes the evidence. It refuses any database name except
`webdev2_week16_test`.
