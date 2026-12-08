# Week 14 checkpoint - F2: CRUD and Reliable Transactions

Folder: `week14/` in the INFOMAN1 repository.
Submission link: <https://github.com/arcticWulf123/infoman1/tree/main/week14>

| File | Purpose |
| --- | --- |
| `lecture.md` | invariant, transaction boundary, ACID, savepoint theory, concurrency analysis |
| `transactions.sql` | executable success, forced-failure and savepoint scenarios |
| `checkpoint.md` | this file |
| `evidence/` | CRUD transcripts, SQL verification, workflow runs, savepoint output, UI screenshots |

The application under test is the WEBDEV2 final project, branch `week14`:
<https://github.com/arcticWulf123/webdev2/tree/week14>. Spring Boot is at that branch root
(`pom.xml`, `src/main/java/com/midterm/`, `src/main/resources/static/`); the frontend is served by
the same application. Nothing is copied into this repository.

---

## 1. Continuity with F1

This week **continues** the F1 domain; it does not replace it.

| F1 asset | Used here as |
| --- | --- |
| `week13/schema.sql` | table definitions for the disposable database (also at `webdev2/docs/week13/schema.sql`) |
| `week13/seed.sql` | 7 departments, 15 employees, 20 ledger rows; reloaded to reset experiments |
| `week13/views.sql` | `v_employee_salary`, used for the `drift` integrity check |
| WEBDEV2 `week14` branch | the application layer (controllers, services, repositories, frontend) |

**New migration: none.** The F2 workflow uses the F1 tables unchanged — `employee.salary` and
`salary_changes` already exist. There is no schema change this week, which is also why no DDL runs
inside any transaction.

---

## 2. Execution order

Two databases are involved:

| Database | Role |
| --- | --- |
| `infoman1_week8` | development database shared with WEBDEV2 |
| `infoman1_week14_check` | disposable database for every experiment below |

```powershell
$mysql = "C:\Program Files\MySQL\MySQL Server 9.7\bin\mysql.exe"

# 1. disposable database
& $mysql -h 127.0.0.1 -P 3307 -u root --default-character-set=utf8mb4 `
  -e "CREATE DATABASE infoman1_week14_check CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci"

# 2. F1 scripts, parent before child
Get-Content -Raw week13\schema.sql | & $mysql -h 127.0.0.1 -P 3307 -u root infoman1_week14_check
Get-Content -Raw week13\seed.sql   | & $mysql -h 127.0.0.1 -P 3307 -u root infoman1_week14_check
Get-Content -Raw week13\views.sql  | & $mysql -h 127.0.0.1 -P 3307 -u root infoman1_week14_check

# 3. SQL scenarios (--force: scenario B expects ERROR 3819 and must continue)
Get-Content -Raw week14\transactions.sql |
  & $mysql -h 127.0.0.1 -P 3307 -u root -t --force infoman1_week14_check

# 4. application against the same disposable database, on a spare port
$env:DB_URL      = "jdbc:mysql://127.0.0.1:3307/infoman1_week14_check?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC"
$env:DB_USER     = "<local user>"
$env:DB_PASSWORD = "<local password>"
java -jar target\taskmanager-0.0.1-SNAPSHOT.jar --server.port=8081
# http://localhost:8081/
```

Every application request in the evidence was sent to `http://localhost:8081` against
`infoman1_week14_check`, so the shared development database was never touched.

`transactions.sql` is re-runnable: section 0 resets the single demo employee to the seeded baseline
before the scenarios start. It contains no `DROP DATABASE`, no `FOREIGN_KEY_CHECKS = 0` and no
production cleanup.

---

## 3. Versions actually used

| Component | Version |
| --- | --- |
| MySQL Server | 9.7.2 (InnoDB; CHECK constraints enforced, requires 8.0.16+) |
| MySQL client (`mysql.exe`) | 9.7 |
| JDK | 26.0.1 |
| Spring Boot | 4.1.1 |
| Hibernate ORM | 7.4.5.Final |
| MySQL Connector/J | 9.7.0 |
| H2 | 2.4.240 (test scope only) |
| Maven Wrapper | 3.9.9 |

---

## 4. Configuration

Names only, never values:

| Variable | Meaning |
| --- | --- |
| `DB_URL` | JDBC URL including host, port, database and flags |
| `DB_USER` | MySQL account the application connects with |
| `DB_PASSWORD` | that account's password |

`src/main/resources/application.properties` reads `${DB_URL}`, `${DB_USER}` and `${DB_PASSWORD}`
and sets `spring.jpa.hibernate.ddl-auto=none`. The frontend receives no credentials; it only calls
the backend on the same origin.

---

## 5. CRUD for the two principal resources

| Requirement | Employee | Department |
| --- | --- | --- |
| Create | `POST /api/employees` → `201`, row 16 created, SQL confirmed | `POST /api/departments` → `201`, id 8 created, SQL confirmed |
| Read | `GET /api/employees/16` → `200` after the create (the reload) | `GET /api/departments/8` → `200` |
| Update | `PUT /api/employees/16` → `200`, `job_title` and `status` changed in SQL | `PUT /api/departments/8` → `200`, name changed in SQL |
| Delete allowed | `DELETE /api/employees/16` → `204`, employee and `HIRE` row gone | `DELETE /api/departments/8` → `204`, row gone |
| Delete blocked | `DELETE /api/employees/9` → `409`, history would be lost | `DELETE /api/departments/2` → `409`, still has 3 employees |
| Duplicate unique value | second `Z9001` → `409`, count stays 1 | second `Sales` → `409`, count stays 1 |
| Blank required value | empty `firstName` → `400` with field error | empty `name` → `400` with field error |
| Missing record id | `GET`/`DELETE /api/employees/999999` → `404` | `GET /api/departments/999999` → `404` |
| Invalid foreign key | `departmentId: 999` → `404` before insert, no row created | not applicable |

### Affected-row handling

- SQL script: `SELECT ROW_COUNT()` after the salary `UPDATE` must report `1`.
- Application: the write path locks the row first (`SELECT ... FOR UPDATE`), so the row is known to
  exist; a missing id becomes `404` before any write. There is no code path that returns success for
  zero changed rows.
- Create/update responses return the persisted state, which the evidence re-reads with a `SELECT`.

### Delete policy

| Case | Result | Rationale |
| --- | --- | --- |
| Employee with only the opening `HIRE` row | `204`; employee + `HIRE` row deleted in one transaction | no history is lost |
| Employee with later ledger rows | `409` "has salary history after hiring" | payroll history must survive |
| Department with employees | `409` "still has employees" | employees cannot be orphaned |
| Department with no employees | `204` | a department can exist without staff |

Foreign keys stay `RESTRICT`; no cascade, no disabled checks.

---

## 6. Transactions

| Scenario | Where | Result |
| --- | --- | --- |
| Successful application workflow (2 records) | `04-committed-workflow.txt` | `POST` → `201`; salary 43650.00 → 44650.00; ledger 1 → 2 rows; drift 0.00; a separate connection reads the new values |
| Forced failure after the first write | `05-failed-workflow.txt` | `POST` → `500`; employee 9 stays 153650.00 with 2 rows; drift 0.00; general log shows `INSERT salary_changes` then the failing `UPDATE employee`, then rollback |
| Same request without the trigger | `05-failed-workflow.txt` | `201`; 203650.00, 3 rows — proves the failure came from the second write |
| Savepoint, partial rollback | `08-savepoint.txt` | 45150.00/4 → `ROLLBACK TO SAVEPOINT` → 44850.00/3 (C1 kept, C2 undone) |
| Savepoint, full rollback | `08-savepoint.txt` | → `ROLLBACK` → 44650.00/2 (C1 also gone) |
| Concurrency | `06-concurrency.txt` | two parallel `+100` → 57350.00, 3 rows, drift 0.00 (a lost update would leave 57250.00 and drift 100) |

The application-side boundary is documented in `07-code-path.txt`: the `@Transactional` method,
the pessimistic lock, and why self-invocation, swallowed exceptions and DDL are not present.

---

## 7. Requirement to evidence

| # | Requirement | Evidence | Result |
| --- | --- | --- | --- |
| R1 | CRUD for employee and department, persisted and verified in MySQL | `02-crud-employees.txt`, `03-crud-departments.txt`, `img-01`–`img-10` | Pass |
| R2 | Invalid input handled: blank, duplicate, missing id, unknown FK | `02`, `03` | Pass — 400 / 409 / 404 |
| R3 | A successful workflow commits two related changes | `04-committed-workflow.txt` | Pass — salary + ledger, drift 0.00 |
| R4 | A forced failure after the first write leaves no partial change | `05-failed-workflow.txt` | Pass — both tables unchanged, general log included |
| R5 | Savepoint distinguishes partial from full rollback | `08-savepoint.txt` | Pass — 4 → 3 → 2 rows |
| R6 | Executable scripts with prerequisites and expected rows | `transactions.sql`, `01-transactions-sql.txt` | Pass |
| R7 | Concurrency risk analysed and controlled | `lecture.md` §5, `06-concurrency.txt` | Pass — `FOR UPDATE` |
| R8 | Application-level transaction code path shown, not just SQL | `07-code-path.txt` | Pass |
| R9 | Delete policy deliberate and enforced | `02`, `03`, `lecture.md` §2 | Pass — 409 guards |

---

## 8. Test log - actual versus expected

| Test | Expected | Actual | Status |
| --- | --- | --- | --- |
| F1 scripts on empty `infoman1_week14_check` | 7 / 15 / 20, drift 0.00 | exactly that, MySQL 9.7.2 | Pass |
| `transactions.sql` scenario A | 44650.00, 2 rows, committed | 44650.00, 2 rows, visible to a second connection | Pass |
| `transactions.sql` scenario B | `ERROR 3819`, state back to 44650.00 | error at the INSERT, `ROLLBACK`, 44650.00 / 2 rows | Pass |
| `transactions.sql` scenario C | 45150/4 → 44850/3 → 44650/2 | exactly that | Pass |
| Employee create | `201`, row + HIRE row in SQL | `201`, employee 16, 1 ledger row | Pass |
| Employee update | `200`, changed columns in SQL | `200`, `Senior QA Tester` / `ON_LEAVE`, salary untouched | Pass |
| Duplicate `emp_code` | rejected, no second row | `409`, count 1 | Pass |
| Blank `firstName` | `400` with field error | `400`, `firstName is required` | Pass |
| Unknown `departmentId = 999` | rejected, no row | `404`, count 0 | Pass |
| Missing id | `404` | `404` for employee and department | Pass |
| Delete with history | `409` | `409` for employee 9 and department 2 | Pass |
| Delete without history | `204`, rows gone | `204`, employee 16 and department 8 gone | Pass |
| Application workflow commit | two rows, drift 0.00 | 44650.00, 2 rows, `GET` returns 44650.00 | Pass |
| Application forced failure | `500`, nothing persisted | `500`, 153650.00 / 2 rows, general log shows INSERT then failed UPDATE | Pass |
| Control retry | `201` | `201`, 203650.00 / 3 rows | Pass |
| Parallel raises | 57350.00, 3 rows, drift 0.00 | 57350.00, 3 rows, drift 0.00 | Pass |
| Seed restored after experiments | 15 / 20, payroll 1131000.00 | exactly that | Pass |

---

## 9. Known issues and limitations

| # | Item | Impact | Plan |
| --- | --- | --- | --- |
| K1 | `transactions.sql` scenario A commits `+1000.00` to employee 5 | Re-running changes the final salary unless section 0 resets it (it does) | Section 0 normalises the demo employee; documented in the file header |
| K2 | Scenario B intentionally raises `ERROR 3819` | Needs `mysql --force`, otherwise the client stops before the rollback | Documented in §2 and in the file |
| K3 | `SELECT ROW_COUNT()` reports 0 if a comment line sits between the DML and the call | Misleading manual output; not an application bug | Comment moved above the `UPDATE`; explained in `lecture.md` §7 |
| K4 | The forced-failure trigger is created and dropped in the disposable database | If it were left installed, raises above 190000.00 would fail | Dropped at the end; `05` shows `remaining_triggers = 0` |
| K5 | Runtime account is still `root` | Too much privilege for the application | INFOMAN1 Week 15 |
| K6 | UI screenshots are copied from the WEBDEV2 `week14` evidence set | They show the same branch and code, not the disposable database | Acceptable for dual-enrolled students; transcripts are the authoritative DB proof |
| K7 | Concurrency test uses two parallel requests, not a load generator | Small sample | Sufficient to show serialization; a higher-load test is not required |
| K8 | `salary >= 0` is a service rule, not a database CHECK | A direct SQL update could store a negative salary | Documented since F1; the service refuses it with `409` |
| K9 | The application must run against `infoman1_week14_check` on port 8081 to reproduce the transcripts | Port and database are not the defaults | Commands are in §2 |

---

## 10. Change log

| Date | Change |
| --- | --- |
| 2026-12-08 | Created `week14/` with `lecture.md`, `transactions.sql`, `checkpoint.md` and `evidence/` |
| 2026-12-08 | Rebuilt `infoman1_week14_check` from the F1 scripts and captured schema, CRUD, workflow, failure, savepoint and concurrency evidence |
| 2026-12-08 | Found and documented a mysql-client quirk: a comment between DML and `ROW_COUNT()` resets the counter to 0 |

---

## 11. Submission checklist

- [ ] Commit `week14/` and push to `origin/main`
- [ ] Submit <https://github.com/arcticWulf123/infoman1/tree/main/week14> to the lecture assignment
- [ ] Submit the same link to the lab assignment
- [ ] Leave the WEBDEV2 `week13` and `week14` branches unchanged
