# Week 13 lecture - Connected Database Foundation and Views

This checkpoint takes the Week 8 database and the existing Spring Boot final project and makes
both **reconstructible**. A reader should be able to rebuild the schema from `schema.sql`, load
fictional rows from `seed.sql`, query the join view from `views.sql`, and see the same rows in the
running application.

- Application: <https://github.com/arcticWulf123/webdev2/tree/week13> (Spring Boot at that branch root)
- Database: `infoman1_week8` (development copy of the Week 8 database)
- Server used: MySQL 9.7.2, InnoDB, CHECK constraints enforced (MySQL 8.0.16+)

The domain is HR / payroll: departments employ people, and each person's pay changes over time.

---

## 1. Six checkable requirements

| # | Requirement | How it is checked |
| --- | --- | --- |
| R1 | The three tables rebuild from `schema.sql` alone, with primary keys, unique keys, foreign keys, CHECK constraints and InnoDB | `SHOW CREATE TABLE` for all three → `evidence/02-show-create-tables.txt` |
| R2 | Seed data is deterministic and self-contained: 7 departments, 15 employees, 20 ledger rows, parent before child | Row counts after a fresh run → `evidence/01-mysql-version-and-tables.txt` |
| R3 | The join view returns one row per employee with department, cached salary, ledger total and a `drift` of `0.00` | `SELECT ... FROM v_employee_salary` → `evidence/05-view-before-after.txt` |
| R4 | Changing a base-table row changes the view output without recreating the view | `UPDATE` + `INSERT`, then the same `SELECT` → `evidence/05-view-before-after.txt` |
| R5 | Invalid data is rejected by the database: duplicate unique value, unknown foreign key, value outside a CHECK | Three rejected inserts with the server's error → `evidence/06`, `07`, `08` |
| R6 | The application read returns the same values as a direct SQL `SELECT` | API JSON versus SQL row, field by field → `evidence/03`, `04` |

Each requirement is a statement about observed behaviour, not about intent. "The system is
user-friendly" would not be testable; "duplicate `emp_code` is rejected with 1062" is.

---

## 2. Baseline audit

The starting point was Week 8's database plus the WEBDEV2 Week 13 application.

| Item | State before this checkpoint | Evidence / file |
| --- | --- | --- |
| MySQL server with the Week 8 database | Working | `infoman1_week8`, server 9.7.2 |
| Spring Boot REST API + vanilla JS frontend | Working | `src/main/java/com/midterm/`, `src/main/resources/static/` |
| Employee list, detail and salary-history reads | Working | `EmployeeController`, `EmployeeService`, `EmployeeRepository` |
| Three related tables with a `drift` check | Working, but split across files | `v_employee_salary` |
| `schema.sql` | **Incomplete**: DDL and the seven department rows in one file | Week 13 draft |
| `seed.sql` | **Incomplete**: built from `employee_week8_backup`, which only existed on the author's laptop | Week 13 draft |
| View file naming | **Incomplete**: `view.sql`, while this milestone names it `views.sql` | - |
| INFOMAN1 folder and database-level evidence | **Missing** | This checkpoint |
| Restricted runtime MySQL account | **Missing** - still `root` | INFOMAN1 Week 15 |

Two of the "working" items were only working because of local state. That is the important
finding: a database that cannot be rebuilt from the repository is not a deliverable.

---

## 3. The data model

### 3.1 ERD

```mermaid
erDiagram
    DEPARTMENT ||--o{ EMPLOYEE : employs
    EMPLOYEE   ||--o{ SALARY_CHANGES : records

    DEPARTMENT {
        BIGINT id PK
        VARCHAR name UK
    }
    EMPLOYEE {
        BIGINT id PK
        CHAR emp_code UK
        VARCHAR first_name
        VARCHAR last_name
        VARCHAR job_title
        DECIMAL salary
        DATE hire_date
        VARCHAR status
        BIGINT department_id FK
    }
    SALARY_CHANGES {
        BIGINT id PK
        BIGINT employee_id FK
        DECIMAL amount_change
        VARCHAR reason
        DATETIME changed_at
    }
```

```text
department 1 ---- * employee 1 ---- * salary_changes
```

- A department has zero or more employees. `department_id` in `employee` is `NOT NULL`, so every
  employee belongs to exactly one department.
- An employee has zero or more ledger rows. In practice there is always at least the opening
  `HIRE` row, but the schema does not force it - that is an application rule.
- `IT` and `Marketing` exist with **no** employees. A department is a fact in its own right, and
  those two provide the "empty filter" test case.

### 3.2 Attributes and constraints

| Table | Column | Type | Null | Key / rule | Why this type |
| --- | --- | --- | --- | --- | --- |
| `department` | `id` | `BIGINT` | no | PK, auto-increment | surrogate key, stable when a name changes |
| | `name` | `VARCHAR(255)` | no | UNIQUE `uk_department_name` | bounded; two departments cannot share a name |
| `employee` | `id` | `BIGINT` | no | PK, auto-increment | referenced by the ledger |
| | `emp_code` | `CHAR(5)` | no | UNIQUE `uk_employee_emp_code` | fixed-width payroll code |
| | `first_name` | `VARCHAR(50)` | no | | bounded |
| | `last_name` | `VARCHAR(50)` | no | | bounded |
| | `job_title` | `VARCHAR(40)` | no | | bounded |
| | `salary` | `DECIMAL(10,2)` | no | | exact money, never `FLOAT` |
| | `hire_date` | `DATE` | no | | a day has no time or timezone |
| | `status` | `VARCHAR(20)` | no | CHECK `chk_employee_status` | three known values |
| | `department_id` | `BIGINT` | no | FK `fk_employee_department` | every employee has a department |
| `salary_changes` | `id` | `BIGINT` | no | PK, auto-increment | append-only row identity |
| | `employee_id` | `BIGINT` | no | FK `fk_salary_changes_employee` | the row must belong to a real employee |
| | `amount_change` | `DECIMAL(10,2)` | no | | signed: raises are positive, deductions negative |
| | `reason` | `VARCHAR(20)` | no | CHECK `chk_salary_changes_reason` | five known values, `HIRE` included |
| | `changed_at` | `DATETIME(6)` | no | | microsecond precision keeps same-day changes ordered |

Money is `DECIMAL(10,2)` because binary floating point cannot represent `0.10` exactly; summing
floats produces cents that drift. `DATE` stores a hire date without inventing a time; `DATETIME(6)`
is used where the exact moment matters.

### 3.3 Functional dependency and normalization

A functional dependency is a rule of the form "if I know X, I know Y". Here:

```text
emp_code -> first_name, last_name, job_title, salary, hire_date, status, department_id
```

`emp_code` is a candidate key (it is UNIQUE and NOT NULL), so every other employee column depends
on it. The primary key `id` determines the same columns, which is why both are keys.

The design is in third normal form:

- **1NF**: every column holds one atomic value. There is no `phone1`/`phone2` and no comma-separated
  list.
- **2NF**: the keys are single columns, so no non-key column can depend on only part of a key.
- **3NF**: no non-key column depends on another non-key column. The department name depends on
  `department_id`, so it lives in `department`, not repeated in every employee row.

### 3.4 One anomaly this prevents

Suppose `employee.department` stored the department **name** as text, as the Week 8 table did:

```text
employee(id, emp_code, ..., department)
```

Renaming "Sales" to "Revenue" then means updating every Sales employee row. Miss one and the
database now claims two different departments. That is an **update anomaly**. The same shape
produces a **delete anomaly** (deleting the last employee also deletes the only record that the
department exists) and an **insert anomaly** (a new department cannot be recorded until someone is
hired into it).

Moving the name into `department` and storing only `department_id` in `employee` removes all three.

### 3.5 A deliberate redundancy, and how it is checked

`employee.salary` is a cached total, and `salary_changes` explains how it got there. Strictly, the
salary could be derived with `SUM(amount_change)`. It is stored anyway because every list and
detail request would otherwise aggregate the whole ledger.

That is controlled redundancy, and it can go wrong: a bug or a manual `UPDATE` can make the two
disagree. The view exposes the difference:

```text
drift = employee.salary - SUM(salary_changes.amount_change)
```

`drift = 0.00` for every row means the two agree. `evidence/05-view-before-after.txt` shows a raw
`UPDATE` producing `drift = 500.00` and the correction returning it to `0.00`.

---

## 4. Schema ownership and reproducibility

`schema.sql` is the only thing that creates the tables. The application runs with:

```properties
spring.jpa.hibernate.ddl-auto=none
```

so Hibernate never creates, alters or drops a table at startup. If it did, the foreign keys and
CHECK constraints added by hand would silently disappear on the next boot.

The files are split on purpose:

| File | Contains | Does not contain |
| --- | --- | --- |
| `schema.sql` | `CREATE TABLE`, keys, constraints, engine | any data |
| `seed.sql` | fictional `INSERT`s, parent before child | table definitions |
| `views.sql` | `CREATE OR REPLACE VIEW` and report queries | base tables |

Reproducing the database on an empty schema:

```powershell
$mysql = "<path to mysql.exe>"
Get-Content -Raw schema.sql | & $mysql -u root infoman1_week13_check
Get-Content -Raw seed.sql   | & $mysql -u root infoman1_week13_check
Get-Content -Raw views.sql  | & $mysql -u root infoman1_week13_check
```

`schema.sql` drops and recreates **its own three tables and view**. It never contains
`DROP DATABASE`, and it does not touch unrelated tables in the Week 8 database. For a retry, create
a new empty database (`infoman1_week13_check`) instead of destroying development data.

`seed.sql` no longer reads `employee_week8_backup`. It contains literal `INSERT`s with fixed ids,
so it produces the same 7 / 15 / 20 rows on any machine.

### What the constraints do and do not enforce

| Rule | Enforced by |
| --- | --- |
| An employee must reference an existing department | FK `fk_employee_department` |
| Two employees cannot share `emp_code` | UNIQUE `uk_employee_emp_code` |
| Status is one of three values | CHECK `chk_employee_status` |
| Ledger reason is one of five values | CHECK `chk_salary_changes_reason` |
| A department with employees cannot be deleted | FK default `RESTRICT` (the app turns this into `409`) |
| Salary never goes below zero | **Application** service rule |
| `salary` always equals the sum of the ledger | **Not a constraint** - detected by `drift` in the view |
| Exactly one opening `HIRE` row per employee | **Application** rule |

A foreign key proves that a referenced row exists. It cannot express "the salary must equal the sum
of another table" or "a deduction may not make pay negative" - those are workflow rules, and they
belong in the service layer where the flow can be rejected with a useful message.

---

## 5. The view

`views.sql` creates `v_employee_salary`. A normal view stores a **SELECT definition**, not rows.
It is evaluated every time it is queried, so it reads current data; it is not a materialized
snapshot and has no storage of its own.

```sql
CREATE OR REPLACE VIEW v_employee_salary AS
SELECT d.name                                   AS department,
       e.id                                     AS employee_id,
       CONCAT(e.first_name, ' ', e.last_name)   AS employee,
       e.job_title                              AS job_title,
       e.status                                 AS status,
       e.salary                                 AS current_salary,
       COUNT(s.id)                              AS change_count,
       COALESCE(SUM(s.amount_change), 0)        AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
FROM employee e
JOIN department d     ON d.id = e.department_id
LEFT JOIN salary_changes s ON s.employee_id = e.id
GROUP BY e.id, d.name, e.first_name, e.last_name, e.job_title, e.status, e.salary;
```

Design notes:

- **`JOIN department`** is an inner join because `employee.department_id` is `NOT NULL`; every
  employee has a department.
- **`LEFT JOIN salary_changes`** keeps an employee visible even with no ledger rows. `COALESCE`
  then reports `ledger_total = 0` instead of `NULL`.
- **`COUNT(s.id)`**, not `COUNT(*)`, so an employee with no rows counts `0` rather than `1`.
- **`GROUP BY`** lists every selected column that is not inside an aggregate. MySQL's
  `ONLY_FULL_GROUP_BY` mode (on by default) rejects anything less precise.
- **`drift`** is the integrity check described above.

Report on top of the view - `GROUP BY` collapses the per-employee rows into one row per department:

```sql
SELECT department, COUNT(*) AS employees, SUM(current_salary) AS payroll
FROM v_employee_salary
GROUP BY department
ORDER BY payroll DESC;
```

**WHERE versus HAVING**: `WHERE` filters individual rows *before* grouping, so it can only see
columns of the base rows. `HAVING` filters whole groups *after* the aggregates are computed, so it
can use `SUM(...)`:

```sql
-- rows that disagree: no grouping, so WHERE
SELECT employee_id, drift FROM v_employee_salary WHERE drift <> 0;

-- groups whose total payroll exceeds 100000: HAVING
SELECT department, SUM(current_salary) AS payroll
FROM v_employee_salary
GROUP BY department
HAVING SUM(current_salary) > 100000;
```

Two limits worth stating:

1. The view aggregates, so it is **read-only**. `INSERT`/`UPDATE`/`DELETE` belong on the base
   tables.
2. A view is **not** a security boundary. MySQL checks the privileges of the definer or invoker and
   the underlying tables, not "the view" as an object. Restricting the runtime account is the next
   milestone.

### Evidence that the view is live

`evidence/05-view-before-after.txt`, employee 5:

| Step | `current_salary` | `change_count` | `ledger_total` | `drift` |
| --- | --- | --- | --- | --- |
| before | 43650.00 | 1 | 43650.00 | 0.00 |
| after `UPDATE employee` + `INSERT salary_changes` | 44650.00 | 2 | 44650.00 | 0.00 |
| after a raw `UPDATE +500` (ledger untouched) | 45150.00 | 2 | 44650.00 | **500.00** |
| reverted | 44650.00 | 2 | 44650.00 | 0.00 |

No `CREATE OR REPLACE VIEW` appears between the steps.

---

## 6. One read, traced from the browser to MySQL and back

Request: the first page of the employee list.

```text
index.html
  -> js/app.js  loadEmployees()          builds /api/employees?page=0&size=5
  -> js/api.js  getJson()                fetch(...) same origin, Accept: application/json
  -> EmployeeController.getAll()         @GetMapping, caps size at 100, PageRequest
  -> EmployeeService.findAll()           @Transactional(readOnly = true), maps entity -> DTO
  -> EmployeeRepository.findAll(pageable) / findByDepartmentId(...)
  -> Hibernate                            SQL from the entity mapping
  -> Connector/J (JDBC driver)            opens a pooled connection with DB_URL/DB_USER/DB_PASSWORD
  -> MySQL 9.7.2 (InnoDB)                 executes SELECT ... ORDER BY id LIMIT ? OFFSET ?
  -> Hibernate                            rows -> Employee entities (department is LAZY)
  -> EmployeeService.toResponse()         entity -> EmployeeResponseDTO
  -> Jackson -> JSON                      Page { content: [...], totalPages, ... }
  -> app.js renderRows()                  reads page.content, writes cells with textContent
```

The DTO boundary matters for two reasons: the lazy `Department` association is not serialized (no
lazy-loading exception, no accidental entity graph), and only the fields the UI needs are exposed.

Why JDBC and JPA are both in the chain: JDBC is the low-level Java interface that speaks the MySQL
wire protocol. Spring Data JPA and Hibernate sit above it and generate SQL. An ORM does not remove
SQL, schema design or connection failures - it hides the repetitive mapping.

Cross-check for employee 1 (`evidence/03-app-read-vs-sql.txt`):

| Field | API response | `SELECT` | Match |
| --- | --- | --- | --- |
| `id` | 1 | 1 | yes |
| `empCode` | E2951 | E2951 | yes |
| `firstName` / `lastName` | Mario / Gutierrez | Mario / Gutierrez | yes |
| `jobTitle` | Sales Manager | Sales Manager | yes |
| `salary` | 107500.00 | 107500.00 | yes |
| `hireDate` | 2022-05-20 | 2022-05-20 | yes |
| `status` | ACTIVE | ACTIVE | yes |
| `departmentId` / name | 2 / Sales | 2 / Sales | yes |

Ten of ten fields match. The screenshot `evidence/04-app-read-crosscheck.png` shows the same row in
the browser, the API JSON and the MySQL client.

---

## 7. Connection handling and why secrets stay outside the repository

The application reads its connection settings from the environment:

```properties
spring.datasource.url=${DB_URL:...}
spring.datasource.username=${DB_USER:root}
spring.datasource.password=${DB_PASSWORD:}
```

The variable names are `DB_URL`, `DB_USER` and `DB_PASSWORD`. Locally they are set in the shell that
starts the application; the committed `application.properties` contains only placeholders and a
local default for the URL. `application.properties.example` documents the shape without a value.
Frontend configuration (`window.API_BASE`) contains no secret, because everything the browser
receives is public.

Why not just commit the password:

- Git history is permanent. Deleting the line in a later commit does not remove it from earlier
  commits or from anyone's clone.
- Screenshots, logs and error messages leak connection strings. A stack trace with a JDBC URL and
  password is a credential disclosure.
- The database account will change. A restricted runtime user is added in Week 15; hard-coded
  credentials would then be wrong *and* leaked.
- The browser never connects to MySQL. It calls the backend, and the backend owns the credentials.

Diagnose connection problems in this order:

1. Is the server running? (service/process, port listening)
2. Is the host and port reachable? (`127.0.0.1:3307` here)
3. Does the database exist? (`SHOW DATABASES`)
4. Are the credentials accepted? (`Access denied` = account/host/privilege, **not** a reason to
   switch permanently to `root`)
5. Do the tables exist? (`SHOW TABLES`)
6. Does the query/mapping match the schema? (column names, types, `ddl-auto`)

`Access denied for user ... (using password: NO)` means the environment variable was not set in the
shell that started the application - not that the schema is wrong.

---

## 8. What this checkpoint proves, and what it does not

Proved: the schema is reconstructible, the view is live, constraints reject bad data, and the
application reads exactly what SQL returns.

Not yet: a restricted runtime account (Week 15), automated tests for the database rules, and a
clean-machine install (Week 17). The current development account is still `root`, which is
acceptable locally but not for the release.
