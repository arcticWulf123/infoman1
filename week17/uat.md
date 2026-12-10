# Week 17 UAT - database release scenarios

**Result: 6 / 6 scenarios passed.** All writes were executed, observed and
rolled back or refused as intended. The release data was unchanged afterwards.

| Item | Value |
| --- | --- |
| Date | 2026-12-10, 15:35 +08:00 |
| Tester | Course author, local rehearsal |
| Database | `infoman1_week17_source` |
| Runtime account | `wk17_runtime@localhost` |
| Report account | `wk17_report@localhost` |
| Runner | `verification.sql`, `report_checks.sql` |
| Trigger | `uat_rollback_trigger.sql` (installed for the run, dropped after) |
| Raw output | `evidence/uat-runtime-transcript.txt`, `evidence/uat-report-transcript.txt` |

The runtime cases run with `mysql --force`: the refusals are expected errors and
the following `ROLLBACK` must still execute.

---

## 1. Scenario matrix

### UAT-1 - create and read

```sql
START TRANSACTION;
INSERT INTO employee (emp_code, ..., salary, ...) VALUES ('Q17A', ..., 4321.00, ...);
SET @q17a := LAST_INSERT_ID();
INSERT INTO salary_changes (...) VALUES (@q17a, 4321.00, 'HIRE', NOW(6));
SELECT ... FROM employee WHERE id = @q17a;
ROLLBACK;
```

| Check | Expected | Actual | Status |
| --- | --- | --- | --- |
| Employee insert | one row | id 12, `Q17A`, `Tester`, `4321.00`, `ACTIVE` | Pass |
| Opening HIRE row | one ledger row | `q17a_ledger_rows = 1` | Pass |
| After rollback | no marker row | `q17a_rows_after_rollback = 0` | Pass |

Evidence: `evidence/uat-runtime-transcript.txt`, case 1.

### UAT-2 - update

```sql
UPDATE employee SET job_title = 'Tester II', status = 'ON_LEAVE' WHERE id = @q17a;
```

| Check | Expected | Actual | Status |
| --- | --- | --- | --- |
| Updated row | new title and status | `Tester II`, `ON_LEAVE` | Pass |
| Same transaction | read inside the transaction sees the change | yes | Pass |
| After rollback | row gone | 0 rows | Pass |

Evidence: same transcript, case 1.

### UAT-3 - deliberate delete policy

The rule is: an employee with post-hire history cannot be deleted; an employee
with only the opening HIRE row can, but the ledger row must be removed first.

| Step | Expected | Actual | Status |
| --- | --- | --- | --- |
| `DELETE FROM employee WHERE id = 1` (has a raise) | refused by the foreign key | `ERROR 1451 ... fk_salary_changes_employee` | Pass |
| Create `Q17B`, delete its HIRE row, then the employee | both delete | `q17b_rows_after_delete = 0` | Pass |
| Rollback the transaction | release data restored | marker rows 0, base data intact | Pass |

The foreign key is the database-level guard. The application adds a friendlier
`409` before it reaches this point; both layers agree that history protects the
employee.

Evidence: same transcript, case 2.

### UAT-4 - report and filter

Run as `wk17_report`, which can read only `v_employee_salary`:

```sql
SELECT COUNT(*), SUM(current_salary), SUM(ledger_total), SUM(drift), MAX(ABS(drift))
  FROM v_employee_salary;
```

| Check | Expected | Actual | Status |
| --- | --- | --- | --- |
| View rows | 9 | 9 | Pass |
| Payroll | 55,321.00 | 55,321.00 | Pass |
| Ledger total | 55,321.00 | 55,321.00 | Pass |
| Total / max drift | 0.00 / 0.00 | 0.00 / 0.00 | Pass |
| Department report | 5 departments represented | Engineering 4 / 26,221.00; Finance 1 / 5,400.00; HR 1 / 4,800.00; IT 1 / 6,500.00; Sales 2 / 12,400.00 | Pass |
| Marketing | no employees, absent from the report | absent | Pass |

Evidence: `evidence/uat-report-transcript.txt`.

### UAT-5 - atomic workflow with a forced failure

The trigger rejects the ledger insert for `999999.99` after the employee insert
has already run inside the open transaction:

```sql
START TRANSACTION;
INSERT INTO employee (...) VALUES ('Q17C', ..., 999999.99, ...);
SET @q17c := LAST_INSERT_ID();
INSERT INTO salary_changes (...) VALUES (@q17c, 999999.99, 'HIRE', NOW(6));
-- trigger: SIGNAL SQLSTATE '45000'
ROLLBACK;
```

| Check | Expected | Actual | Status |
| --- | --- | --- | --- |
| Trigger message | proves the employee row was visible before the failure | `week17 UAT forced failure after employee insert; employee_rows=1` | Pass |
| Employees before | 9 | 9 | Pass |
| Employees after rollback | 9 | 9 | Pass |
| Marker rows after rollback | 0 | `Q17A/Q17B/Q17C = 0` | Pass |

The `employee_rows=1` detail matters: the failure happened **after** the first
write, so this proves a real transaction rollback, not a validation rejection
before any work.

Evidence: same transcript, case 3.

### UAT-6 - least privilege

| Step | Expected | Actual | Status |
| --- | --- | --- | --- |
| `wk17_report` reads `employee` | denied | `ERROR 1142` | Pass |
| `wk17_runtime` updates `salary_changes` | denied | `ERROR 1142` | Pass |
| `wk17_runtime` creates a table | denied | `ERROR 1142` | Pass |
| `wk17_report` reads the view | allowed | 9 rows, drift 0.00 | Pass |

Evidence: `evidence/privilege-denials.txt`.

---

## 2. Final state

`evidence/uat-final-state.txt`:

```
employees 9 | ledger_rows 13 | payroll 55321.00
marker_rows (Q17A/Q17B/Q17C) 0
```

This confirms every destructive case ended in `ROLLBACK` and the release data is
exactly as it was before UAT.

---

## 3. Application-level cross-check

The same schema was exercised through the WEBDEV2 packaged application. That
suite is recorded in `webdev2/docs/week17/uat.md`:

- 18 browser checks across the 6 required application scenarios;
- authorized CRUD and salary ledger;
- reader role denied at the API, not just in the UI;
- pagination and empty filter;
- forced rollback returning `409` with no partial row;
- logout and restart persistence (`W17A` still `4,421.00`).

That evidence is shared, not re-invented here. This document covers the database
guarantees underneath it.

---

## 4. Limitations

- The 30-minute session timeout is an application concern and was not waited
  out; it is covered by the WEBDEV2 UAT notes.
- The report view is not exposed over HTTP; it is verified as the report
  account.
- The UAT trigger is test-only. It is installed for the run and dropped
  afterwards; it is not part of the release schema.
- Dates and payroll are fictional. No real employee data was used.
