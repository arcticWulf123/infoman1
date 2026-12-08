# Week 14 lecture - F2: CRUD and Reliable Transactions

Week 13 made the database reconstructible. This checkpoint makes the **application** able to
change it without leaving half-finished business operations behind.

- Application: <https://github.com/arcticWulf123/webdev2/tree/week14> (Spring Boot at that branch root)
- Database: `infoman1_week8` in development; every experiment here ran in a disposable
  `infoman1_week14_check` rebuilt from `week13/schema.sql` → `seed.sql` → `views.sql`
- Server: MySQL 9.7.2, InnoDB, CHECK constraints enforced
- Domain: unchanged from F1 — `department` → `employee` → `salary_changes`

---

## 1. The business rule this week defends

```text
Every employee's cached salary equals the sum of that employee's ledger rows.
```

In SQL:

```sql
employee.salary = SUM(salary_changes.amount_change)   -- per employee
```

Two tables carry the truth:

| Table | Role in the workflow |
| --- | --- |
| `employee.salary` | the cached number every screen reads |
| `salary_changes` | the append-only history that explains it |

A raise is therefore **two writes**, and the rule above is only true if both happen.

### Why the boundary is exactly these two tables

- The workflow starts when the service locks the employee row.
- It ends when the proxy commits.
- `department` is read (to render the name) but not modified, so it is outside the boundary.
- Nothing else in the application writes `salary_changes`: creation adds the opening `HIRE` row in
  its own transaction, and the update endpoint deliberately has no `salary` field.

```text
POST /api/employees/{id}/salary-changes
  BEGIN
    SELECT ... FROM employee WHERE id = ? FOR UPDATE   <- boundary opens, row locked
    UPDATE employee SET salary = ?                     <- write 1
    INSERT INTO salary_changes (...) VALUES (...)      <- write 2
  COMMIT                                               <- boundary closes, both durable
  (on any runtime exception: ROLLBACK                  <- neither survives)
```

### Write outcomes we refuse to treat as success

| Situation | Handling |
| --- | --- |
| Employee id does not exist | `404`, no transaction started beyond the failed lookup |
| `reason = HIRE` posted manually | `400`; `HIRE` belongs to creation only |
| `amountChange = 0` | `400`; it would record nothing |
| New salary below zero | `409`; the deduction is refused before any write |
| Unknown `departmentId` on create | `404`; the department lookup fails before `employee` is written |

A success response that changed no row is a bug, not a feature. The application checks state
before writing and verifies the outcome after, which is what `ROW_COUNT()` does for the manual
script.

---

## 2. CRUD for the two principal resources

Both resources support create, list/detail read, update and delete through the application, and
every mutation is checked in MySQL immediately afterwards.

| Resource | Create | Read | Update | Delete |
| --- | --- | --- | --- | --- |
| `employee` | `POST /api/employees` → `201` | `GET /api/employees`, `GET /api/employees/{id}` | `PUT /api/employees/{id}` → `200` | `DELETE /api/employees/{id}` → `204` or `409` |
| `department` | `POST /api/departments` → `201` | `GET /api/departments`, `GET /api/departments/{id}` | `PUT /api/departments/{id}` → `200` | `DELETE /api/departments/{id}` → `204` or `409` |

### How a write is handled, step by step

1. **Locate by primary key.** `findById` (read paths) or `findByIdForUpdate` (write paths).
2. **Check current state.** Does the department still have employees? Does the employee have
   history beyond `HIRE`? Is the name or code already taken?
3. **Perform the targeted operation.** One statement or one entity mutation, not a blind overwrite
   of every column.
4. **Verify the result.** The service returns the saved state, and the evidence file runs a
   `SELECT` in a second connection to confirm the row really changed.

### Affected-row handling

The manual script checks `ROW_COUNT() = 1` after the salary `UPDATE`. The application reaches the
same guarantee differently: it reads the row `FOR UPDATE` first, so the row is known to exist and
cannot change under it, then writes and returns the committed value. A missing id is turned into
`404` before any write; there is no path that reports success for zero rows.

### Delete policy, chosen deliberately

| Case | Result | Why |
| --- | --- | --- |
| Employee with only the opening `HIRE` row | `204`, both rows removed | nothing historical is lost |
| Employee with any later ledger row | `409` "has salary history after hiring" | deleting would erase payroll history |
| Department with employees | `409` "still has employees" | the employees would lose their parent |
| Department with no employees | `204` | a department is a fact in its own right |

No cascading delete is configured. The foreign keys stay at `RESTRICT`, so even a direct SQL
delete cannot silently remove history; `FOREIGN_KEY_CHECKS = 0` is never used.

Soft deletion was rejected: nothing in the requirements asks to keep a deleted employee visible,
and every query would then need a status filter that can be forgotten.

### Parameter binding

All values travel as bound parameters: Spring Data JPA repository methods (`findById`, `@Param`)
and `@RequestBody` DTOs, whose values Hibernate sends as JDBC parameters. No SQL string is built by
concatenation, so a value like `Z9001'; DROP TABLE employee; --` is stored as text or rejected by
validation, never executed. The database constraints remain the last guardrail for any client that
skips the form.

---

## 3. ACID, applied to this workflow

| Property | What it means here | Where it is visible |
| --- | --- | --- |
| **Atomicity** | the salary update and the ledger insert are one unit; a failure removes both | `05-failed-workflow.txt`: `500`, salary still 153650.00, still 2 ledger rows |
| **Consistency** | the invariant `salary = SUM(ledger)` holds before and after; CHECKs and FKs still apply | `drift = 0.00` after every scenario; rejected invalid reason `3819` |
| **Isolation** | a concurrent raise cannot read the same "before" salary and overwrite it | `06-concurrency.txt`: 57150 → 57350 with 3 rows, not 57250 with drift 100 |
| **Durability** | after `COMMIT` the values survive for other connections | `04-committed-workflow.txt`: a separate mysql connection reads 44650.00 and the new RAISE row |

Transactions do not repair bad logic. If the service forgot to insert the ledger row, atomicity
would faithfully commit a wrong result. That is why the invariant is stated first and the
`drift` column exists to expose violations.

---

## 4. Commit, rollback and savepoint

`transactions.sql` runs all three shapes against seeded employee 5. Full transcript:
`evidence/01-transactions-sql.txt`.

| Scenario | Steps | Result |
| --- | --- | --- |
| **A — commit** | lock, `UPDATE +1000`, `INSERT RAISE`, `COMMIT` | 44650.00, 2 rows, drift 0.00, durable |
| **B — failure + full rollback** | `UPDATE +500` (succeeds), `INSERT reason='PROMOTION'` (rejected by CHECK `3819`), `ROLLBACK` | back to 44650.00, 2 rows, drift 0.00 |
| **C — savepoint** | `+200` ×2 writes, `SAVEPOINT`, `+300` ×2 writes, `ROLLBACK TO SAVEPOINT`, `ROLLBACK` | 45150.00/4 → 44850.00/3 → 44650.00/2 |

### Why B proves more than "rollback works"

Inside the transaction, between the two writes, the state is deliberately inconsistent:

```text
cached_salary 45150.00 | ledger_total 44650.00 | drift 500.00
```

The salary moved but the ledger did not. That is exactly the partial state a marker should refuse.
`ROLLBACK` removes it, and the same `SELECT` returns `44650.00 | 44650.00 | 0.00`.

### What a savepoint does and does not do

```text
START TRANSACTION
  write 1, write 2          <- both still pending
  SAVEPOINT after_two_writes
  write 3, write 4          <- both still pending
  ROLLBACK TO SAVEPOINT     <- undoes 3 and 4 only
  SELECT                    <- 1 and 2 are visible: 44850.00, 3 rows
ROLLBACK                    <- undoes 1 and 2 as well: 44650.00, 2 rows
```

A savepoint is a marker **inside** the transaction. It is not a commit, and rolling back to it does
not end the transaction — the final `ROLLBACK` still discards everything. In the evidence, C3 keeps
the 200.00 raise and C4 removes it.

---

## 5. The concurrency risk, and the control

The race, stated concretely: two managers both open the same employee and submit `+100`.

```text
without a lock                          with SELECT ... FOR UPDATE
T1 read 57150.00                        T1 lock, read 57150.00, write 57250.00, commit
T2 read 57150.00  (stale)               T2 waits ...
T1 write 57250.00, commit               T2 lock, read 57250.00, write 57350.00, commit
T2 write 57250.00, commit
=> 2 ledger rows (+200) but salary +100  => 3 rows and salary 57350.00, drift 0.00
```

The control is `EmployeeRepository.findByIdForUpdate` with `@Lock(LockModeType.PESSIMISTIC_WRITE)`,
which Hibernate renders as `SELECT ... FOR UPDATE`. The second transaction blocks until the first
commits, so it reads the fresh value instead of the stale one.

`06-concurrency.txt` shows the actual result: request A returns `currentSalary: 57250.00`, request B
returns `57350.00`, and the table reads `57350.00 | 3 rows | 0.00`. A lost update would have left
`57250.00` with `drift 100.00`.

The lock is held only for the two writes, never while a user fills a form. The interface is used by
one person in the demo, but the policy is documented anyway because the API accepts concurrent
requests.

**Alternative that would also work:** a conditional update
`UPDATE employee SET salary = salary + ? WHERE id = ? AND salary + ? >= 0`, then check
`ROW_COUNT() = 1`. The project uses the lock because it also needs the current salary for the
response and the zero-floor check.

---

## 6. Where the boundary lives in the code

`EmployeeService.applySalaryChange` is `@Transactional` and is called from
`EmployeeController.addSalaryChange`, a different bean, so the call passes through Spring's proxy
and a transaction is actually opened. Three traps from the guide and how this code avoids them:

| Trap | Avoided because |
| --- | --- |
| Self-invocation (`this.method()`) skips the proxy | the entry point is the controller, not another service method |
| Catching and suppressing an exception commits anyway | service exceptions are unchecked and never caught inside the method |
| DDL inside the transaction implicitly commits | the schema is created by `schema.sql`; no `CREATE`/`ALTER` runs in the workflow |
| A new connection per statement splits the transaction | both repositories share the connection Hibernate checked out for the transaction |

The full source of the method and the lock is reproduced in `evidence/07-code-path.txt`.

---

## 7. Reproducing everything

```powershell
$mysql = "<path to mysql.exe>"

# 1. disposable database
& $mysql -h 127.0.0.1 -P 3307 -u root -e "CREATE DATABASE infoman1_week14_check CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci"

# 2. F1 scripts, in order
Get-Content -Raw ..\week13\schema.sql | & $mysql -h 127.0.0.1 -P 3307 -u root infoman1_week14_check
Get-Content -Raw ..\week13\seed.sql   | & $mysql -h 127.0.0.1 -P 3307 -u root infoman1_week14_check
Get-Content -Raw ..\week13\views.sql  | & $mysql -h 127.0.0.1 -P 3307 -u root infoman1_week14_check

# 3. SQL scenarios
Get-Content -Raw transactions.sql | & $mysql -h 127.0.0.1 -P 3307 -u root -t --force infoman1_week14_check

# 4. the application, pointed at the same database, on a spare port
$env:DB_URL      = "jdbc:mysql://127.0.0.1:3307/infoman1_week14_check?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC"
$env:DB_USER     = "<user>"
$env:DB_PASSWORD = "<password>"
java -jar taskmanager-0.0.1-SNAPSHOT.jar --server.port=8081
```

Two practical notes discovered while producing the evidence:

1. **`--force` is required** for the script, because scenario B intentionally triggers `ERROR 3819`.
   Without it the client stops before the rollback and the later sections never run.
2. **A comment line between a DML statement and `SELECT ROW_COUNT()` resets the counter to 0.** The
   mysql client sends the comment-only line as an empty statement and the next `ROW_COUNT()` reports
   that, not the `UPDATE`. The script keeps the comment above the `UPDATE` and this is why.

---

## 8. Evidence map

| Claim | Evidence |
| --- | --- |
| Employee CRUD, validation, unique and missing-id handling | `02-crud-employees.txt` |
| Department CRUD, delete guard, duplicate name | `03-crud-departments.txt` |
| Two writes commit together and are visible elsewhere | `04-committed-workflow.txt` |
| Failure after the first write leaves no partial change | `05-failed-workflow.txt` |
| Concurrent raises serialize, no lost update | `06-concurrency.txt` |
| The transaction boundary in the application source | `07-code-path.txt` |
| All three transaction scenarios execute as documented | `01-transactions-sql.txt` |
| Partial rollback versus full rollback | `08-savepoint.txt` |
| The same operations in the browser | `img-01` … `img-10` |

## 9. What is still open

- The development account is still `root`; a restricted runtime user arrives in Week 15.
- Automated tests for these rules are Week 16 work; this checkpoint proves them by execution.
- The concurrency test uses two clients. A higher-load test is not required, and the lock's waiting
  behaviour is a known cost.
