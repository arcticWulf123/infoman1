# Week 13 checkpoint - Connected Database Foundation and Views

Folder: `week13/` in the INFOMAN1 repository.
Submission link: <https://github.com/arcticWulf123/infoman1/tree/main/week13>

| File | Purpose |
| --- | --- |
| `schema.sql` | the three tables, keys, foreign keys and CHECK constraints (no data) |
| `seed.sql` | 7 departments, 15 employees, 20 ledger rows - fictional and deterministic |
| `views.sql` | `v_employee_salary` plus the report and integrity queries |
| `lecture.md` | requirements, audit, ERD, normalization, view theory, read trace, secrets |
| `checkpoint.md` | this file |
| `evidence/` | schema inspection, rejected inputs, view before/after, app-to-SQL match |

The application under test is the WEBDEV2 final project, branch `week13`:
<https://github.com/arcticWulf123/webdev2/tree/week13>. The Spring Boot application is at that
branch root (`pom.xml`, `src/main/java/com/midterm/`, `src/main/resources/static/`); the frontend is
served by the same application from `src/main/resources/static/`. No duplicate copy is kept in this
repository.

---

## 1. Execution order

The deliverables rebuild into an **empty** database. Two databases are involved:

| Database | Role |
| --- | --- |
| `infoman1_week8` | development database the running application uses (shared with WEBDEV2) |
| `infoman1_week13_check` | disposable database for the rebuild and the rejected-input tests |

Using a separate database matters: `schema.sql` drops and recreates its three tables, so running it
against the development database would wipe the rows the app is demonstrating.

```powershell
# 1. Create an empty database (MySQL client 9.7, server 9.7.2 on port 3307 locally)
$mysql = "C:\Program Files\MySQL\MySQL Server 9.7\bin\mysql.exe"
& $mysql -h 127.0.0.1 -P 3307 -u root -e "CREATE DATABASE infoman1_week13_check CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci"

# 2. Run the three files in order
Get-Content -Raw schema.sql | & $mysql -h 127.0.0.1 -P 3307 -u root infoman1_week13_check
Get-Content -Raw seed.sql   | & $mysql -h 127.0.0.1 -P 3307 -u root infoman1_week13_check
Get-Content -Raw views.sql  | & $mysql -h 127.0.0.1 -P 3307 -u root infoman1_week13_check

# 3. Check the result
& $mysql -h 127.0.0.1 -P 3307 -u root -t infoman1_week13_check -e "SELECT VERSION(); SHOW TABLES; SELECT COUNT(*) FROM employee;"
```

Notes:

- Use the **server** version above, not the client's. `SELECT VERSION()` is in
  `evidence/01-mysql-version-and-tables.txt` and reports `9.7.2`.
- The Windows client rejects `mysql -e "source schema.sql"` (`ERROR 1064: Unknown command '\G'`-style
  parsing); piping the file with `Get-Content -Raw`, or typing `source schema.sql` inside an
  interactive `mysql>` prompt, both work.
- Do not put the password in a file. Set `$env:MYSQL_PWD` for the current shell or let `-p` prompt
  for it. Nothing in this folder contains a working credential.
- To retry, drop and recreate `infoman1_week13_check`, or create another empty database. Never point
  this at a database whose rows you need.

The application itself:

```powershell
$env:DB_URL      = "jdbc:mysql://127.0.0.1:3307/infoman1_week8?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC"
$env:DB_USER     = "<your local user>"
$env:DB_PASSWORD = "<your local password>"
cd <webdev2 clone>
.\mvnw.cmd spring-boot:run
# http://localhost:8080/
```

All three variables must be set in the **same** shell that starts Maven. Without `DB_PASSWORD` the
startup fails with `Access denied ... (using password: NO)`, which is a missing environment
variable, not a schema problem.

---

## 2. Versions actually used

| Component | Version |
| --- | --- |
| MySQL Server | 9.7.2 (InnoDB; CHECK constraints enforced, requires 8.0.16+) |
| MySQL client (`mysql.exe`, used for all evidence) | 9.7 |
| JDK | 26.0.1 |
| Spring Boot | 4.1.1 |
| Hibernate ORM | 7.4.5.Final |
| MySQL Connector/J | 9.7.0 |
| H2 | 2.4.240 (test scope only, not the final persistence target) |
| Maven Wrapper | 3.9.9 |

`SHOW CREATE TABLE` was run with `--default-character-set=utf8mb4` so the CHECK clauses print as
`_utf8mb4'ACTIVE'` rather than a console-specific character set.

---

## 3. Configuration

Only names, never values:

| Variable | Meaning |
| --- | --- |
| `DB_URL` | JDBC URL, including host, port, database and connection flags |
| `DB_USER` | MySQL account the application connects with |
| `DB_PASSWORD` | that account's password |

`src/main/resources/application.properties` reads them with `${DB_URL}`, `${DB_USER}` and
`${DB_PASSWORD}` and sets `spring.jpa.hibernate.ddl-auto=none`, so the schema is owned by
`schema.sql`. `application.properties.example` at the application root shows the shape with
placeholders.

Application location: `webdev2` branch `week13`, repository root. Database location: the Week 8
database `infoman1_week8`, extended by `schema.sql`.

---

## 4. Requirement to evidence

| # | Requirement | Evidence | Result |
| --- | --- | --- | --- |
| R1 | Three tables rebuild from `schema.sql` alone, with PK, UNIQUE, FK, CHECK, InnoDB | `01-mysql-version-and-tables.txt`, `02-show-create-tables.txt` | Pass - 3 tables + view; InnoDB; all constraints present |
| R2 | Deterministic, self-contained seed, parent before child | `01-mysql-version-and-tables.txt` | Pass - 7 departments, 15 employees, 20 ledger rows |
| R3 | Join view returns one row per employee with department, salary, ledger total and `drift = 0.00` | `05-view-before-after.txt` | Pass - 15 rows, every `drift` 0.00 |
| R4 | View reflects a base-table change without being recreated | `05-view-before-after.txt` | Pass - 43650.00 -> 44650.00, `change_count` 1 -> 2 |
| R5 | Duplicate unique, unknown FK and invalid CHECK values are rejected | `06`, `07`, `08` | Pass - 1062, 1452, 3819; no rows inserted |
| R6 | Application read matches a direct SQL `SELECT` | `03-app-read-vs-sql.txt`, `04-app-read-crosscheck.png` | Pass - 10 of 10 fields match |

---

## 5. Test log - actual results

| Test | Expected | Actual | Status |
| --- | --- | --- | --- |
| Run `schema.sql` on empty `infoman1_week13_check` | no errors, 3 tables | 3 tables created | Pass |
| Run `seed.sql` | 7 / 15 / 20 rows | 7 / 15 / 20 | Pass |
| Run `views.sql` | view created, report rows | 15 report rows, department totals | Pass |
| `SELECT VERSION()` | 8.0.16+ | 9.7.2 | Pass |
| Engine check | InnoDB | department, employee, salary_changes all InnoDB | Pass |
| Duplicate `emp_code = 'E2951'` | rejected | `ERROR 1062 ... key 'employee.uk_employee_emp_code'` | Pass |
| Duplicate department `'Sales'` | rejected | `ERROR 1062 ... key 'department.uk_department_name'` | Pass |
| Employee with `department_id = 999` | rejected | `ERROR 1452 ... fk_employee_department` | Pass |
| Status `'RETIRED'` | rejected | `ERROR 3819 ... chk_employee_status` | Pass |
| Ledger reason `'PROMOTION'` | rejected | `ERROR 3819 ... chk_salary_changes_reason` | Pass |
| View before change (employee 5) | 43650.00 / 1 / 43650.00 / 0.00 | exactly that | Pass |
| View after `UPDATE` + `INSERT` | 44650.00 / 2 / 44650.00 / 0.00 | exactly that, view not recreated | Pass |
| Raw `UPDATE` without ledger row | `drift` non-zero | 45150.00 / 44650.00 / **500.00** | Pass (detected) |
| Revert the raw update | back to 0.00 | 44650.00 / 44650.00 / 0.00 | Pass |
| `GET /api/employees/1` vs `SELECT` | same values | 10 of 10 fields match | Pass |
| Count of rejected rows afterwards | unchanged | `E2951` count 1, `BAD01` count 0 | Pass |

---

## 6. Known issues and limitations

| # | Item | Impact | Plan |
| --- | --- | --- | --- |
| K1 | `schema.sql` drops and recreates its three tables | Running it against the populated development database wipes its data | Always rebuild in a disposable database; documented above |
| K2 | `salary = SUM(ledger)` is not a database constraint | A manual `UPDATE` can create drift | Detected by `v_employee_salary.drift`; the application writes both rows in one transaction (Week 14) |
| K3 | One opening `HIRE` row per employee is an application rule | The database accepts an employee with no ledger rows | Accepted; the view uses `LEFT JOIN` so such a row still appears |
| K4 | `salary >= 0` is enforced by the service, not by a CHECK | A direct SQL insert could store a negative salary | Week 14 service rule plus existing `drift` reporting |
| K5 | The development account is still `root` | Too much privilege for a runtime account | INFOMAN1 Week 15 adds a restricted user with table-level grants and no DDL |
| K6 | Week 8 tables (`employee_week8_backup`, `pet`, `student`, `course`, `enrollment`, `user`, `app_user`, `user_profile`) remain in `infoman1_week8` | None - they are unrelated and untouched | Left in place; the deliverables do not depend on them |
| K7 | Seed uses fixed ids | Rows created by the app after seeding continue at 16 / 21 / 8 | Intentional (deterministic seed) |
| K8 | The empty `week 13` folder may still exist on the author's laptop | Cosmetic; it is not tracked by Git | Close the editor holding it, then delete it |
| K9 | The application's `application.properties` has a local default `DB_USER:root` | A clean machine must set the environment variables | Documented; Week 17 replaces the default |

---

## 7. Change log

| Date | Change |
| --- | --- |
| 2026-12-07 | Created `week13/` with `schema.sql` (DDL split from data), `seed.sql` (literal, self-contained, no `employee_week8_backup`), `views.sql` (view + report and integrity queries), `lecture.md`, `checkpoint.md` |
| 2026-12-07 | Rebuilt the schema in a fresh `infoman1_week13_check` database and captured schema, constraint-failure, view before/after and application-to-SQL evidence |

---

## 8. Submission checklist

- [ ] Push this folder to the INFOMAN1 repository (`git push origin main`)
- [ ] Submit <https://github.com/arcticWulf123/infoman1/tree/main/week13> to the lecture assignment
- [ ] Submit the same link to the lab assignment
- [ ] Leave the WEBDEV2 `week13` branch unchanged
