# Week 18 setup, smoke test, and safe restore

This is the frozen final database release. The SQL in `release/` is the same
reviewed `wk17-1` release used by the final application in
`https://github.com/arcticWulf123/webdev2`, branch `finals`.

## Prerequisites

| Item | Verified value |
| --- | --- |
| MySQL server and client | 9.7.2 at `127.0.0.1:3307` |
| Shell | Windows PowerShell 5.1 |
| Application | WEBDEV2 `finals`, packaged JAR on port 8083 |
| Source database | `infoman1_week17_source` (disposable) |
| Restore database | `infoman1_week17_restore` (separate, empty target) |

Passwords are environment variables loaded locally; do not put them in SQL,
PowerShell history, Git, or the video.

```powershell
. "$env:TEMP\opencode\week17-secrets.ps1"
. "$env:TEMP\opencode\week16-secrets.ps1" # MYSQL_ROOT_PASSWORD
```

## Install from a clean checkout

Use a new database. The release deliberately does not create or drop it, so an
incorrect database name cannot silently erase data.

```sql
CREATE DATABASE infoman1_week17_source
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
```

From this repository root, run the versioned files in order. `<` is PowerShell
input redirection: it sends each SQL file to the MySQL client.

```powershell
$db = 'infoman1_week17_source'
$mysql = 'C:\Program Files\MySQL\MySQL Server 9.7\bin\mysql.exe'
& $mysql -h 127.0.0.1 -P 3307 -u root -p $db < .\week18\release\schema.sql
& $mysql -h 127.0.0.1 -P 3307 -u root -p $db < .\week18\release\migrations\001_add_salary_changes_employee_changed.sql
& $mysql -h 127.0.0.1 -P 3307 -u root -p $db < .\week18\release\seed.sql
& $mysql -h 127.0.0.1 -P 3307 -u root -p $db < .\week18\release\views.sql
```

Apply `release/access_control.sql` only after replacing its placeholders in an
**untracked local copy**. `release/execution_order.md` provides the exact safe
substitution command and the separate backup/restore-account procedure.

## Smoke test

The expected clean-release values are six departments, eight employees, eleven
ledger rows, total payroll `50900.00`, and report `drift` `0.00`.

```sql
SELECT (SELECT COUNT(*) FROM department) AS departments,
       (SELECT COUNT(*) FROM employee) AS employees,
       (SELECT COUNT(*) FROM salary_changes) AS ledger_rows,
       (SELECT ROUND(SUM(salary), 2) FROM employee) AS payroll;
SELECT COUNT(*) AS view_rows, ROUND(SUM(current_salary), 2) AS payroll,
       ROUND(SUM(drift), 2) AS drift
FROM v_employee_salary;
```

The final observed output is retained in `evidence/release-counts.txt`.
Then start the application with the restricted runtime account:

```powershell
$env:DB_URL = "jdbc:mysql://127.0.0.1:3307/$db?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC"
$env:DB_USER = 'wk17_runtime'
$env:DB_PASSWORD = $env:WK17_RUNTIME_PASSWORD
java -jar target\taskmanager-0.0.1-SNAPSHOT.jar --server.port=8083
```

Use the application repository's provisioning profile first to create the
local application users; it stores BCrypt hashes rather than plain passwords.
`GET /health` must report both application and database as `UP`.

## Safe restore rehearsal

Restore only into a new, empty target and use different target account names.
The release account template begins with `REVOKE ALL`; reusing the source names
would remove the source grants.

```sql
CREATE DATABASE infoman1_week17_restore
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
```

Follow sections 7–9 of `release/execution_order.md`: dump only the four base
tables with `wk17_backup`, restore as `wk17_restore`, reinstall the view from
`release/views.sql`, then provision `wk17_restore_runtime` and
`wk17_restore_report`. Point the application at the target only after that.

The final restore check is recorded in `evidence/restore-verification.txt`:
the target has `6 / 8 / 11 / 50900.00`, the view has zero drift, the target
runtime account cannot update the ledger, and the target report account cannot
read `employee` directly.
