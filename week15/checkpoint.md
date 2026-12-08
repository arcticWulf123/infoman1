# Week 15 checkpoint - F3: Database Accounts and Least Privilege

Folder: `week15/` in the INFOMAN1 repository.
Submission link: <https://github.com/arcticWulf123/infoman1/tree/main/week15>

| File | Purpose |
| --- | --- |
| `lecture.md` | permission matrix, identity vs application user, host scope, definer/invoker, one real diagnosis |
| `access_control.sql` | sanitized create / grant / revoke / restore template (placeholders, no passwords) |
| `checkpoint.md` | this file |
| `evidence/` | identity output, runtime CRUD, denials, diagnosis, report drill, revoke/restore, final state |

The application under test is the WEBDEV2 final project, branch `week15`:
<https://github.com/arcticWulf123/webdev2/tree/week15>, commit `ab67e72`. Spring Boot is at
that branch root (`pom.xml`, `src/main/java/com/midterm/`, `src/main/resources/static/`);
the frontend is served by the same application. Nothing is copied into this repository.

> Week 15 of WEBDEV2 also adds an application-level login (`auth_user`). This week's
> grants cover the three domain tables and the report view; the application users table
> and its `SELECT`-only grant are in WEBDEV2 `docs/week15/schema_security.sql`. Applying
> that file after `access_control.sql` completes the runtime setup. The database
> privilege evidence in this folder is unaffected: the `hr_app` identity, its DML grants
> and its lack of DDL are the same at both branches.

---

## 1. Continuity with F1 and F2

This week **continues** the same domain; it does not replace it.

| Earlier asset | Used here as |
| --- | --- |
| `week13/schema.sql` | the schema whose ownership is being separated from the runtime account |
| `week13/seed.sql` | deterministic baseline: 7 departments, 15 employees, 20 ledger rows |
| `week13/views.sql` | `v_employee_salary`, the one object the report account may read |
| `week14/transactions.sql` | the create/delete and salary workflows whose privileges are being scoped |
| WEBDEV2 `week15` branch | the application layer that connects as `hr_app` |

**New migration: none.** No table was created, altered or dropped. Week 15 changes access
rights, not structure. That is deliberate: the runtime account has no DDL privilege, so
every structural change remains a maintainer task.

**Difference from Week 14:** Week 14 ran its experiments in a disposable
`infoman1_week14_check`. Week 15 provisions and tests against the **real development
database** `infoman1_week8`, because the point is to prove the actual application can run
without `root`. All test rows were removed afterwards; evidence 07 confirms the baseline.

---

## 2. Execution order

```powershell
# 1. Confirm the real database is at the Week 13 baseline and has no probe objects
mysql -h 127.0.0.1 -P 3307 -u root infoman1_week8 -e "
  SELECT COUNT(*) FROM department;
  SELECT COUNT(*) FROM employee;
  SELECT COUNT(*) FROM salary_changes;"

# 2. Substitute placeholders in a LOCAL copy of access_control.sql, then run as admin.
#    (The committed file keeps <RUNTIME_PASSWORD> and <REPORT_PASSWORD>.)
$sql = Get-Content .\access_control.sql -Raw
$sql = $sql.Replace('<RUNTIME_PASSWORD>', $runtimePw).Replace('<REPORT_PASSWORD>', $reportPw)
$sql | mysql -h 127.0.0.1 -P 3307 -u root

# 3. Identity proof, one fresh session per account (evidence 01)
mysql -h 127.0.0.1 -P 3307 -u hr_app    infoman1_week8 -e "SELECT USER(), CURRENT_USER(), DATABASE(); SHOW GRANTS;"
mysql -h 127.0.0.1 -P 3307 -u hr_report infoman1_week8 -e "SELECT USER(), CURRENT_USER(), DATABASE(); SHOW GRANTS;"

# 4. Application as hr_app, validation on, spare port (evidence 02)
$env:DB_URL      = 'jdbc:mysql://127.0.0.1:3307/infoman1_week8?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC'
$env:DB_USER     = 'hr_app'
$env:DB_PASSWORD = $runtimePw
java -jar target\taskmanager-0.0.1-SNAPSHOT.jar --server.port=8081 --spring.jpa.hibernate.ddl-auto=validate

# 5. Denials and report drills (evidence 03, 05, 06); the diagnosis is evidence 04.
# 6. Stop the app, confirm the baseline and grants (evidence 07).
```

`access_control.sql` never drops an account. A re-run of sections 1–3 is the safe reset;
section 6 is a commented-out manual cleanup for deliberate use only.

---

## 3. Versions actually used

| Component | Version |
| --- | --- |
| MySQL Server | 9.7.2 (InnoDB, `CHECK` enforced) |
| Spring Boot | 4.1.1 |
| Hibernate ORM | 7.4.5.Final |
| MySQL Connector/J | 9.7.0 |
| Java | JDK 26.0.1 |
| Maven Wrapper | 3.9.9 |
| OS / shell | Windows, PowerShell 5.1 |

`@@skip_name_resolve` is `0`, which is why `@'localhost'` matches connections to
`127.0.0.1`. `@@port` is `3307`. Both were checked before implementation.

---

## 4. Configuration

Credentials are environment variables; nothing secret is in the repository.

| Variable | Value used | Notes |
| --- | --- | --- |
| `DB_URL` | `jdbc:mysql://127.0.0.1:3307/infoman1_week8?...` | same database as previous weeks |
| `DB_USER` | `hr_app` | not `root` |
| `DB_PASSWORD` | generated locally | never printed, committed or screenshotted |
| `spring.jpa.hibernate.ddl-auto` | `validate` (run override) | committed value stays `none` |
| server port | `8081` | avoids a possible other instance on `8080` |

`src/main/resources/application.properties` defaults remain:

```properties
spring.datasource.url=${DB_URL:jdbc:mysql://127.0.0.1:3307/infoman1_week8?...}
spring.datasource.username=${DB_USER:root}
spring.datasource.password=${DB_PASSWORD:}
spring.jpa.hibernate.ddl-auto=none
```

The `validate` value was passed on the command line for this run, so the branch history
still shows the project's normal `none`. Schema ownership is unchanged: `week13/schema.sql`
is the source of truth.

Password handling: generated with a cryptographic RNG, passed through `MYSQL_PWD` or the
process environment, stored only in an untracked temp folder for the duration of the run.

---

## 5. Accounts and the enforced matrix

| Account | Exists for | Grants actually shown by `SHOW GRANTS` |
| --- | --- | --- |
| `root@localhost` | maintainer | full administrative privileges |
| `hr_app@localhost` | Spring Boot | DML on `department`, `employee`; `SELECT, INSERT, DELETE` on `salary_changes` |
| `hr_report@localhost` | reporting | `SELECT` on `v_employee_salary` only |

| Object | `hr_app` | `hr_report` |
| --- | --- | --- |
| `department` | `SELECT, INSERT, UPDATE, DELETE` | — |
| `employee` | `SELECT, INSERT, UPDATE, DELETE` | — |
| `salary_changes` | `SELECT, INSERT, DELETE` | — |
| `v_employee_salary` | — | `SELECT` |
| schema DDL | denied | denied |

Deliberate omissions, each with a reason:

- **No `UPDATE` on `salary_changes`** — append-only ledger; no code path rewrites it.
- **`DELETE` on `salary_changes` is present** — required to remove an employee's opening
  `HIRE` row before deleting the employee. Evidence 04 shows what breaks without it.
- **No view grant for `hr_app`** — the application never queries the view.
- **No base-table grant for `hr_report`** — the view's `SQL SECURITY DEFINER` context
  supplies the join; the report account stays view-only.
- **No `CREATE/ALTER/DROP`** for either limited account.

Both accounts are `@'localhost'`; no `'%'` account exists (evidence 07).

---

## 6. Application behaviour under the restricted account

The app was started as `hr_app` with `ddl-auto=validate` and exercised over HTTP.

| Operation | Result | SQL verification |
| --- | --- | --- |
| startup + schema validation | started on 8081 | no DDL issued; metadata only |
| create department | `201` | row present |
| create employee | `201` | employee row + opening `HIRE` ledger row |
| update employee | `200` | job title and status changed, salary untouched |
| salary change `RAISE +2500` | `201` | cached salary `52500.00`, 2 ledger rows, drift `0.00` |
| delete employee with history | `409` | business rule, even though `DELETE` is granted |
| delete employee with only `HIRE` | `204` | employee and ledger row both removed |
| update department | `200` | name changed |
| delete department with an employee | `409` | business rule |
| `CREATE TABLE` / `ALTER TABLE` from the app account | `1142` | no table or column created |

`information_schema.PROCESSLIST` showed the live pool's connections as `hr_app`, not `root`
(evidence 02).

---

## 7. Requirement to evidence

| Requirement | Feature | Evidence |
| --- | --- | --- |
| Runtime account is not `root` and CRUD still works | `hr_app@localhost` + environment credentials | `02-runtime-crud.txt` (pool snapshot + full CRUD) |
| Identity is correctly identified | `USER()`, `CURRENT_USER()`, `DATABASE()`, `SHOW GRANTS` | `01-identities.txt` |
| Report identity is read-only and limited to the intended report | `hr_report@localhost` with view-only grant | `05-report-account.txt` (view works; base tables and writes `1142`) |
| Denied runtime schema change | no DDL grants | `03-runtime-denials.txt` (`CREATE`, `ALTER` `1142`) |
| Denied report write | view-only grant | `05-report-account.txt` (`INSERT`, `DELETE` `1142`) |
| `REVOKE` removes an effective permission | revoke drill + `SHOW GRANTS` | `06-revoke-restore.txt` (`1142` after revoke) |
| Restoration verified | `GRANT` back, new session | `06-revoke-restore.txt` (15 rows again) |
| One real privilege diagnosis | missing `DELETE` on `salary_changes` | `04-privilege-diagnosis.txt` |
| No secrets in repo, evidence or UI source | placeholders + env vars | `access_control.sql`, all evidence files |
| Least privilege documented, not improvised | matrix + rationale | `lecture.md` §3, this file §5 |

---

## 8. Test log - actual versus expected

| # | Action | Expected | Actual |
| --- | --- | --- | --- |
| 1 | `CREATE TABLE` as `hr_app` | `1142` | `1142 CREATE command denied` |
| 2 | `ALTER TABLE` as `hr_app` | `1142` | `1142 ALTER command denied` |
| 3 | confirm no probe table/column | 0 / 0 | 0 / 0 |
| 4 | `SELECT` base table as `hr_report` | `1142` | `1142 SELECT command denied` |
| 5 | `INSERT` ledger as `hr_report` | `1142` | `1142 INSERT command denied` |
| 6 | `DELETE` ledger as `hr_report` | `1142` | `1142 DELETE command denied` |
| 7 | view read as `hr_report` | 15 rows | 15 rows, payroll `1131000.00`, drift `0.00` |
| 8 | revoke view `SELECT`, reconnect | `1142` | `1142 SELECT ... for table 'v_employee_salary'` |
| 9 | restore grant, reconnect | 15 rows | 15 rows |
| 10 | delete employee without `DELETE` grant | `500` + log `1142` | `500`, log `DELETE command denied` |
| 11 | restore grant, repeat delete | `204` | `204` |
| 12 | final baseline | 7 / 15 / 20, drift 0 | 7 / 15 / 20, drift `0.00` |

One expected shape difference: the revoke test initially connected with the schema as its
default database and failed at `USE` time with `1044` (database access), not `1142`. The
evidence was regenerated with no default database and a fully qualified name, so the
denial names the view itself. `1044` would have proved less, because it confuses "cannot
open the schema" with "cannot read this object".

`--force` was used for multi-statement denial sessions so the client continues after an
error; the denial is proven by the `1142` lines and the unchanged schema, not by the exit
code.

---

## 9. Known issues and limitations

1. **One extra table grant on the WEBDEV2 `week15` branch.** The application reads
   `auth_user` at login. Apply WEBDEV2 `docs/week15/schema_security.sql` after
   `access_control.sql`; otherwise login fails while every domain-table privilege above
   still works. The grant is `SELECT` only, so the runtime account still cannot create
   or promote users.
2. **A missing privilege surfaces as `500`.** The generic handler is safe (no SQL details
   in the response) but operationally noisy. Mapping `1142` to a logged `403` would shorten
   diagnosis without exposing internals.
3. **The view's definer is `root`.** It works and is the MySQL default, but a dedicated
   locked-down definer account would be better in production. Dropping `root` would break
   the view until it is recreated.
4. **Local-only transport.** `useSSL=false` on `127.0.0.1` is acceptable for the assignment;
   a deployed database needs TLS and network isolation. Host scoping is already `localhost`.
5. **Password rotation is manual.** Re-running `access_control.sql` resets both passwords
   from the local copy; there is no scheduled rotation.
6. **Application-level users are separate.** WEBDEV2 `week15` adds `reader` and
   `manager` logins; person-level roles are a different layer from database
   identities and are not replaced by grants.
7. **`USAGE ON *.*` appears for both accounts.** It is the default account marker and grants
   nothing; it is not a finding.

---

## 10. Change log

| Change | Reason |
| --- | --- |
| Added `week15/access_control.sql` | reproducible, sanitized account provisioning |
| Created `hr_app@localhost` and `hr_report@localhost` | separate runtime and reporting identities |
| Granted per-table DML instead of database-wide rights | least privilege; no rights on unrelated Week 8 leftovers |
| Omitted `UPDATE` on `salary_changes` | ledger is append-only |
| Kept `DELETE` on `salary_changes` | employee delete must remove the opening `HIRE` row |
| Granted `SELECT` on the view to `hr_report` only | define the report boundary in the database |
| Passed `ddl-auto=validate` at run time | prove the app needs no DDL; keep `none` committed |
| Pointed the app at `hr_app` via environment variables | remove `root` from the runtime path |
| Documented the `1142` diagnosis and the revoke/restore drill | show the failure mode and the verification, not just the happy path |
| No schema migration | F3 changes access, not structure |
| Relinked to WEBDEV2 `week15` and documented the `auth_user` grant | dual-course submission must point at the week 15 application |

---

## 11. Submission checklist

- [x] `lecture.md` — matrix, identity separation, host scope, definer/invoker, diagnosis
- [x] `access_control.sql` — placeholders only, no real passwords, no `DROP USER`, idempotent
- [x] `checkpoint.md` — setup, versions, config, evidence table, known issues, change log
- [x] `evidence/01`…`07` — every required proof, from correctly identified sessions
- [x] No secrets in the repository, evidence, or application source
- [x] Database left at the Week 13 baseline; app stopped
- [x] Commit and push to `main`
- [ ] Submit `.../tree/main/week15` to **both** Moodle assignments
- [x] Relink to the WEBDEV2 `week15` branch (branch built and pushed)
