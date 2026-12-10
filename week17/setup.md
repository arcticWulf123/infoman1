# Week 17 setup - database release and restore

This folder is the INFOMAN1 half of the Week 17 release. It installs the same
schema revision (`wk17-1`) and object names as the WEBDEV2 application branch
`week17`.

Everything runs on a disposable local MySQL database. The real Week 8 database
`infoman1_week8` is never used here.

---

## 1. Prerequisites

| Item | Value used |
| --- | --- |
| MySQL Server | 9.7.2 at `127.0.0.1:3307` |
| Client | `mysql.exe`, `mysqldump.exe` (MySQL 9.7) |
| Shell | Windows PowerShell 5.1 |
| Source database | `infoman1_week17_source` (new, disposable) |
| Restore target | `infoman1_week17_restore` (new, empty) |
| Application (for the workflow check) | `C:\Users\User\webdev2`, branch `week17` |

---

## 2. Local secrets

Passwords are read from environment variables. Nothing secret is committed.

```powershell
. "$env:TEMP\opencode\week17-secrets.ps1"
. "$env:TEMP\opencode\week16-secrets.ps1"   # MYSQL_ROOT_PASSWORD
```

| Variable | Purpose |
| --- | --- |
| `MYSQL_ROOT_PASSWORD` | create databases/accounts, install the view |
| `WK17_RUNTIME_PASSWORD` | `wk17_runtime`, and the restore runtime account |
| `WK17_REPORT_PASSWORD` | `wk17_report`, and the restore report account |
| `WK17_BACKUP_PASSWORD` | `wk17_backup` |
| `WK17_RESTORE_PASSWORD` | `wk17_restore` |

---

## 3. Install the source release

The command below lives in the WEBDEV2 repository because it also provisions
the application accounts. It is safe to run from there:

```powershell
cd C:\Users\User\webdev2
.\docs\week17\release_setup.ps1
```

It creates `infoman1_week17_source`, then applies:

| Order | File | Purpose |
| --- | --- | --- |
| 1 | `release/schema.sql` | tables, constraints, `auth_user` |
| 2 | `release/migrations/001_add_salary_changes_employee_changed.sql` | composite history index |
| 3 | `release/seed.sql` | fictional 6 / 8 / 11 rows |
| 4 | `release/views.sql` | `v_employee_salary` |
| 5 | `release/access_control.sql` (substituted) | runtime and report grants |

Expected result:

```
departments  employees  ledger_rows  payroll
6            8          11           50900.00
view_rows    view_salary  ledger_total  drift
8            50900.00     50900.00      0.00
```

The script throws if those invariants do not hold. It refuses any database name
except `infoman1_week17_source`.

If you prefer the raw commands, `release/execution_order.md` shows each
`mysql ... < file` step. The install uses reviewed SQL, not Hibernate.

---

## 4. Accounts

| Account | Scope | Privileges |
| --- | --- | --- |
| `wk17_runtime` | source | CRUD on department/employee; SELECT/INSERT/DELETE on `salary_changes`; SELECT on `auth_user` |
| `wk17_report` | source | SELECT on `v_employee_salary` only |
| `wk17_backup` | source | SELECT, SHOW VIEW, TRIGGER, LOCK TABLES |
| `wk17_restore` | target | CREATE, INSERT, ALTER, INDEX, REFERENCES, SELECT |
| `wk17_restore_runtime` | target | same shape as `wk17_runtime`, separate name |
| `wk17_restore_report` | target | SELECT on the target view |

The ledger deliberately has **no `UPDATE`** grant. The runtime account cannot
create, alter or drop anything.

Each installed database has its own account pair. Reusing the source names on
the target would revoke the source grants, because the sanitized template
starts with `REVOKE ALL PRIVILEGES` on the named account.

---

## 5. Database UAT

The SQL cases are in `verification.sql` and `report_checks.sql`. They are run
as the restricted accounts:

```powershell
$mysql = "C:\Program Files\MySQL\MySQL Server 9.7\bin\mysql.exe"

# Install the UAT-only trigger (dropped after the run).
$env:MYSQL_PWD = $env:MYSQL_ROOT_PASSWORD
Get-Content .\uat_rollback_trigger.sql -Raw |
  & $mysql -h 127.0.0.1 -P 3307 -u root infoman1_week17_source
Remove-Item Env:\MYSQL_PWD

# Runtime cases. --force is required: the expected refusals must not stop
# the following ROLLBACK statement.
$env:MYSQL_PWD = $env:WK17_RUNTIME_PASSWORD
Get-Content .\verification.sql -Raw |
  & $mysql -h 127.0.0.1 -P 3307 -u wk17_runtime --force --verbose --table `
    infoman1_week17_source
Remove-Item Env:\MYSQL_PWD

# Report cases.
$env:MYSQL_PWD = $env:WK17_REPORT_PASSWORD
Get-Content .\report_checks.sql -Raw |
  & $mysql -h 127.0.0.1 -P 3307 -u wk17_report --verbose --table `
    infoman1_week17_source
Remove-Item Env:\MYSQL_PWD
```

Every write is inside a transaction that ends in `ROLLBACK`, so the release
data is unchanged. Observed results are in `uat.md` and `evidence/`.

---

## 6. Backup and restore

```powershell
cd C:\Users\User\webdev2
.\docs\week17\backup_restore_rehearsal.ps1
```

The rehearsal:

1. creates the empty `infoman1_week17_restore`;
2. provisions `wk17_backup` and `wk17_restore`;
3. dumps only `department`, `employee`, `salary_changes`, `auth_user`;
4. strips `DEFINER`, `CREATE DATABASE`, `USE` and `DROP TABLE`;
5. restores as `wk17_restore`;
6. installs the view from `views.sql`;
7. provisions the target runtime/report accounts;
8. checks counts, selected rows and view drift.

Expected after restore (source has the UAT marker `W17A`):

```
6 departments | 9 employees | 13 ledger rows | payroll 55,321.00
view rows 9 | drift 0.00
```

See `restore_report.md` for the full observed transcript and the issues found.

---

## 7. Reproducing from zero

```powershell
# Source
.\docs\week17\release_setup.ps1

# Database UAT (trigger, runtime cases, report cases)

# Restore rehearsal
.\docs\week17\backup_restore_rehearsal.ps1

# Application users on the target, then start the app against it
.\docs\week17\provision_users.ps1 -Database infoman1_week17_restore
```

The destructive scripts are name-guarded. `infoman1_week8` is never referenced.
