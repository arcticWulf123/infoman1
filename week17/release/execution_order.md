# Release execution order — revision wk17-1

This folder is the complete database half of the Week 17 release. It installs
into a **new empty database** and never points at `infoman1_week8`.

## 1. Prerequisites

| Item | Value used in the rehearsal |
| --- | --- |
| MySQL Server | 9.7.2 at `127.0.0.1:3307` |
| Client | `mysql.exe` (MySQL 9.7) |
| OS / shell | Windows, PowerShell 5.1 |
| Application | WEBDEV2 branch `week17` |
| Source database | `infoman1_week17_source` (new, disposable) |
| Restore target | `infoman1_week17_restore` (new, empty) |
| Runtime account | `wk17_runtime@localhost` (source) |
| Report account | `wk17_report@localhost` (source) |
| Restore runtime | `wk17_restore_runtime@localhost` (target) |
| Restore report | `wk17_restore_report@localhost` (target) |
| Backup account | `wk17_backup@localhost` (rehearsal only) |
| Restore account | `wk17_restore@localhost` (rehearsal only) |

The target must use its own account names. Reusing `wk17_runtime` on the target
would revoke the source grants, because the template starts with `REVOKE ALL`.

The database name in the commands below is a placeholder. Use a name the
release owner has agreed to; the scripts in the INFOMAN1 folder refuse any name
that does not start with `infoman1_week17_`.

## 2. Create the database

The installer does **not** drop or create a database for you. That is a
deliberate safety boundary. As a maintainer:

```sql
CREATE DATABASE infoman1_week17_source
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
```

If the database already exists, stop. Do not reuse a database that contains
data from another week. For a disposable local rehearsal, dropping and
recreating the *named disposable* database is allowed and is documented in
`../setup.md`; it is never automatic.

## 3. Install the objects, in this order

```powershell
$db = 'infoman1_week17_source'
mysql -h 127.0.0.1 -P 3307 -u root $db < release/schema.sql
mysql -h 127.0.0.1 -P 3307 -u root $db < release/migrations/001_add_salary_changes_employee_changed.sql
mysql -h 127.0.0.1 -P 3307 -u root $db < release/seed.sql
mysql -h 127.0.0.1 -P 3307 -u root $db < release/views.sql
```

Why this order:

1. **schema.sql** creates the tables. No rows yet.
2. **migration 001** adds the composite history index. Running it before the
   seed avoids maintaining the index on every seed insert, and the migration is
   a no-op if the index is already present.
3. **seed.sql** inserts the fictional rows. It uses only `INSERT`; there is no
   `TRUNCATE` or `DELETE`.
4. **views.sql** creates the report view. Views are code, so they are installed
   from this versioned file rather than restored from a dump. That also avoids
   importing a source-specific `DEFINER`.

Expected after step 4:

```
departments 6 | employees 8 | ledger rows 11 | payroll 50,900.00
view rows 8 | drift 0.00
```

## 4. Provision the two least-privilege accounts

Copy `access_control.sql` to a local untracked file, substitute the three
placeholders, and run it as a maintainer:

```powershell
$sql = Get-Content release/access_control.sql -Raw
$sql = $sql.Replace('<DB_NAME>', $db).
            Replace('<RUNTIME_USER>', 'wk17_runtime').
            Replace('<REPORT_USER>', 'wk17_report').
            Replace('<RUNTIME_PASSWORD>', $env:WK17_RUNTIME_PASSWORD).
            Replace('<REPORT_PASSWORD>', $env:WK17_REPORT_PASSWORD)
$sql | mysql -h 127.0.0.1 -P 3307 -u root
```

The placeholder file stays in Git; the substituted copy must not. The runtime
account gets DML on the three domain tables and `SELECT` on `auth_user` only.
The report account gets `SELECT` on `v_employee_salary` only.

The maintenance template (`access_control_maintenance.sql`) is for the
backup/restore rehearsal and is not part of the application runtime.

## 5. Provision the application users

`seed.sql` deliberately leaves `auth_user` empty. Run the application's
one-off provisioning profile against the release database, using a maintainer
connection and local test passwords:

```powershell
$env:DB_URL      = "jdbc:mysql://127.0.0.1:3307/$db?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC"
$env:DB_USER     = 'root'
$env:DB_PASSWORD = $env:MYSQL_ROOT_PASSWORD
$env:PROVISION_READER_PASSWORD  = $env:WK17_READER_PASSWORD
$env:PROVISION_MANAGER_PASSWORD = $env:WK17_MANAGER_PASSWORD
java -jar target\taskmanager-0.0.1-SNAPSHOT.jar --spring.profiles.active=provision
```

The profile writes BCrypt hashes, never plain passwords. Re-running updates the
two users instead of duplicating them.

## 6. Run the release

```powershell
$env:DB_URL      = "jdbc:mysql://127.0.0.1:3307/$db?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC"
$env:DB_USER     = 'wk17_runtime'
$env:DB_PASSWORD = $env:WK17_RUNTIME_PASSWORD
$env:SESSION_COOKIE_SECURE = 'false'   # local HTTP only; true behind HTTPS
java -jar target\taskmanager-0.0.1-SNAPSHOT.jar --server.port=8083
```

Open <http://127.0.0.1:8083/> and sign in with a locally provisioned test user.
`GET /health` must return `{"status":"UP","database":"UP"}`.

## 7. Backup

Use the dedicated backup identity; never the application account, never root in
the routine.

```powershell
mysqldump -h 127.0.0.1 -P 3307 -u wk17_backup -p `
  --single-transaction --no-tablespaces --skip-add-drop-table --skip-add-locks `
  --skip-masking-policies --set-gtid-purged=OFF --no-create-db --skip-comments `
  $db department employee salary_changes auth_user > backup.sql
```

The dump:

- names the four tables explicitly, so the report view is not imported and no
  source `DEFINER` can break the restore;
- omits `CREATE DATABASE` and `USE` (`--no-create-db`), so it cannot overwrite
  the source by accident;
- omits `DROP TABLE` (`--skip-add-drop-table`), so it only creates into an
  empty target;
- takes a consistent InnoDB snapshot (`--single-transaction`), without locking
  the source for the whole export.

Freeze schema changes during the backup/restore window: concurrent DDL can
still invalidate the snapshot assumption.

## 8. Restore into a new, empty target

```sql
CREATE DATABASE infoman1_week17_restore
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
```

```powershell
$target = 'infoman1_week17_restore'
mysql -h 127.0.0.1 -P 3307 -u wk17_restore -p $target < backup.sql
mysql -h 127.0.0.1 -P 3307 -u root $target < release/views.sql
```

The restore identity creates the tables and inserts the rows; the maintainer
then installs the view from reviewed SQL. Finally, apply
`access_control.sql` to the target with target-specific account names so the
runtime/report grants exist there (the dump does **not** recreate MySQL accounts
or grants), and provision the application users again:

```powershell
$sql = Get-Content release/access_control.sql -Raw
$sql = $sql.Replace('<DB_NAME>', $target).
            Replace('<RUNTIME_USER>', 'wk17_restore_runtime').
            Replace('<REPORT_USER>', 'wk17_restore_report').
            Replace('<RUNTIME_PASSWORD>', $env:WK17_RUNTIME_PASSWORD).
            Replace('<REPORT_PASSWORD>', $env:WK17_REPORT_PASSWORD)
$sql | mysql -h 127.0.0.1 -P 3307 -u root
```

Point the application at the target with `DB_USER=wk17_restore_runtime`.

## 9. Verify the restore

Check, on the target:

- table counts and selected business rows;
- `v_employee_salary` totals and `drift = 0.00`;
- the constraints still reject a duplicate code, an invalid FK and a bad
  status;
- the runtime account is still least-privilege;
- the packaged application connects to the target and completes the main
  workflow.

The exact commands and observed output are in the INFOMAN1 repository:
`week17/restore_report.md`, `week17/evidence/`, and
`docs/week17/evidence/backup/` in this repository.

## 10. What this release deliberately does not do

- It does not dump or restore the MySQL system databases.
- It does not include real personal or production data.
- It does not put a password in a tracked file.
- It does not let the application account create or alter objects.
- It does not treat a dump as a substitute for the reviewed schema/view SQL.
