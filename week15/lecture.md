# Week 15 lecture - F3: Database Accounts and Least Privilege

Week 13 built the schema and Week 14 proved the transactions. Week 15 changes **who is
allowed to touch the database**. Until now the Spring Boot application connected as
`root`; that is convenient on a laptop and unacceptable anywhere else, because a bug or
an injected statement would run with administrator rights.

The result of this week is three clearly separated identities, three sets of rights, and
evidence that each one is enforced by MySQL itself.

- Application: <https://github.com/arcticWulf123/webdev2/tree/week14> (Spring Boot at that branch root)
- Database: `infoman1_week8` — the real development database, already built from
  `week13/schema.sql` → `seed.sql` → `views.sql`
- Server: MySQL 9.7.2, InnoDB, CHECK constraints enforced
- Domain: unchanged from F1 — `department` → `employee` → `salary_changes` → `v_employee_salary`

> The application branch is `week14` because the WEBDEV2 Week 15 work (login, hashed
> passwords, application roles) is a separate deliverable that does not exist yet. The
> database-side work below does not depend on it, and the checkpoint will be relinked to
> the `week15` branch when it exists.

---

## 1. Two different questions that people confuse

There are two independent questions, and this week is about the second one:

| Question | Answered by | Example |
| --- | --- | --- |
| May **this person** delete an employee? | application logic / roles | "only an HR manager sees Delete" |
| May **this connection** run `DELETE`? | MySQL grants | `hr_app` may delete from `employee` |

Neither replaces the other:

- A hidden Delete button is **not** security. Anyone can send
  `DELETE /api/employees/12` with `curl`.
- A MySQL grant is **not** a business rule. `hr_app` holds `DELETE` on `employee`, yet the
  API still returns `409` when the employee has salary history — evidence 02 shows exactly
  that.
- The browser **never** holds a database credential. It talks HTTP to Spring Boot; only the
  backend opens a MySQL connection. "Put the password in the frontend" is never a solution.

Application users and database users are also not the same thing:

| | Application user | Database account |
| --- | --- | --- |
| Stored in | a table such as `app_user` | `mysql.user` |
| Proves | a person logged in | a process may connect |
| Password | hashed (`BCrypt`) | MySQL authentication plugin |
| Lifetime | created by a signup/admin screen | created by an administrator |

A person logging in as `riley@example.com` does not become `hr_app`. The backend still
uses its one service account for every request; if per-user database accounts were
required, the app would have to hold every user's database password, which is worse.

---

## 2. The three identities

| Identity | Account | Who uses it | Purpose |
| --- | --- | --- | --- |
| Maintainer | `root@localhost` | me, manually | owns the schema, creates accounts, applies migrations |
| Runtime | `hr_app@localhost` | the Spring Boot process | application data only |
| Report | `hr_report@localhost` | a reporting job or analyst | reads one approved report |

`root` is not used by the application at any point in this week's evidence. Evidence 02
shows the live pool's connections are `hr_app`, taken from
`information_schema.PROCESSLIST`.

---

## 3. The permission matrix

Written **before** any grant was issued, not reconstructed afterwards:

| Object | `hr_app` | `hr_report` | `root` (maintainer) |
| --- | --- | --- | --- |
| `department` | `SELECT, INSERT, UPDATE, DELETE` | — | all + DDL |
| `employee` | `SELECT, INSERT, UPDATE, DELETE` | — | all + DDL |
| `salary_changes` | `SELECT, INSERT, DELETE` | — | all + DDL |
| `v_employee_salary` | — | `SELECT` | owner/definer |
| `CREATE / ALTER / DROP / INDEX / REFERENCES` | denied | denied | allowed |

### Why each line is shaped that way

- **`department`, `employee`** — the application has full CRUD screens for both, so all
  four DML verbs are genuinely used.
- **`salary_changes`: no `UPDATE`** — the ledger is append-only by design. Nothing in the
  application rewrites history, so the privilege is not granted. "We might need it later"
  is how least privilege dies.
- **`salary_changes`: `DELETE` is required** — creating an employee also inserts the
  opening `HIRE` row. Deleting that employee must remove the child row first or the foreign
  key blocks the delete. This looks like an over-grant until you read the delete path;
  omitting it is a real bug. Section 7 is the story of diagnosing exactly that.
- **`v_employee_salary`: no grant for `hr_app`** — the application never queries the view.
  The report account exists to read it. Granting it to the runtime account would add access
  with no caller.
- **No DDL for either limited account** — the schema is not the application's property.
  A runtime account that can `ALTER TABLE` can also break every query that depends on it.

Two details that are easy to miss:

1. `GRANT` is per **database object**. `GRANT SELECT ON infoman1_week8.employee` cannot be
   reused to read `infoman1_week8.pet`, even by the same user.
2. Every account starts with `USAGE ON *.*`. That is not a privilege — it is the "account
   exists" marker and grants nothing. Seeing it in `SHOW GRANTS` is normal.

---

## 4. Least privilege includes the host

The account name is only half of a MySQL identity. The full account is `'user'@'host'`:

```sql
CREATE USER 'hr_app'@'localhost' ...;   -- matches this machine only
CREATE USER 'hr_app'@'%'         ...;   -- matches ANY host that can reach the port
```

`'%'` is the default shortcut in many tutorials and it quietly turns "the app on my laptop"
into "anyone who knows the password and can reach port 3307". This project uses
`@'localhost'` for both limited accounts.

Connecting over TCP to `127.0.0.1` still matches `@'localhost'` here because the server
resolves the address back to a hostname: `@@skip_name_resolve = 0`. On a server with name
resolution disabled, `127.0.0.1` would need its own account. That is a configuration
detail worth checking rather than assuming.

Evidence 01 shows `CURRENT_USER()` returning `hr_app@localhost` and `hr_report@localhost`
from the application's protocol, not just from a manual shell.

---

## 5. Views, definers and invokers

A view is a stored `SELECT`, not a copy of rows and not a separate permission system.
What matters is **whose privileges MySQL uses when it runs that `SELECT`**:

| `SQL SECURITY` | Privileges checked | Consequence |
| --- | --- | --- |
| `DEFINER` (default) | the view's creator | a user with `SELECT` on the view needs no rights on the base tables |
| `INVOKER` | the user running the query | the user needs `SELECT` on every base table the view touches |

`v_employee_salary` is the default:

```sql
CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW ...
```

That is why `hr_report` can read the report while `SELECT COUNT(*) FROM employee` returns
`ERROR 1142` (evidence 05). The view is doing the join with `root`'s rights, and `hr_report`
only needs permission on the view itself.

Three cautions:

1. **A view is not a security boundary on its own.** If you also grant `hr_report` `SELECT`
   on `employee`, the view grants nothing extra. The boundary is the grant list, not the
   object type.
2. **The definer must be trustworthy.** Because the view runs as `root`, a careless view can
   expose rows the invoker could not otherwise read. Keep definitions reviewed and narrow.
3. **`DEFINER` must exist.** If the definer account is dropped, the view breaks until it is
   recreated. Production views are usually owned by a dedicated, locked-down account rather
   than a human's `root`.

Granting `SELECT` on just the view is the smallest useful reporting permission, and it is
what the matrix asks for.

---

## 6. Operational details that trip people up

### `CREATE USER` and `GRANT` are separate

MySQL 8+ split account creation from privilege assignment:

```sql
CREATE USER 'hr_app'@'localhost' IDENTIFIED BY '<password>';   -- account, no rights
GRANT SELECT, INSERT ON appdb.employee TO 'hr_app'@'localhost'; -- now it can do something
```

`GRANT` can implicitly create a user, but doing it in two steps is clearer and lets the
account exist with zero privileges while you review the matrix.

### No `FLUSH PRIVILEGES` is needed

`GRANT` and `REVOKE` update the in-memory privilege tables immediately. `FLUSH PRIVILEGES`
is only for when you edited the `mysql` tables directly with `INSERT`/`UPDATE`, which this
project never does. Evidence 04 restores a grant and the very next HTTP request succeeds on
an already-open pooled connection.

### `REVOKE` removes the privilege only if nothing else supplies it

If a user has both `SELECT ON db.*` and `SELECT ON db.v_employee_salary`, revoking the
second changes nothing: the database-level grant still covers the view. This is why the
drill in evidence 06 first reads `SHOW GRANTS` and confirms only `USAGE` remains after the
revoke. A "revoke did not work" report is almost always a second, broader grant.

### Who owns schema changes

| Setting | This project | Why |
| --- | --- | --- |
| `spring.jpa.hibernate.ddl-auto` (committed) | `none` | `week13/schema.sql` owns the schema; Hibernate must not invent or rewrite it |
| same property, Week 15 run | `validate` | startup fails if code and schema disagree, which is exactly what you want in production |
| runtime DDL grants | none | `validate` only reads metadata; it never needs `CREATE`, `ALTER` or `DROP` |

`validate` is not a migration tool. It cannot add a column; it only refuses to start when
the code expects something the database does not have. Actual changes are made by the
maintainer running reviewed SQL, then deployed.

> `validate` needs to see the tables in `information_schema`. A user with **some**
> privilege on a table can see its metadata, so the narrow grants above are sufficient;
> a user with no grants on the database cannot validate anything.

---

## 7. One real privilege diagnosis

This was reproduced, not invented. It is the kind of failure that appears after someone
"cleans up" permissions.

### Symptom

Deleting an employee that had just been created returned **HTTP 500**, while the same
request had returned `204` minutes earlier. Creating employees still returned `201`.

### Investigation

1. The API body is deliberately generic: `{"status":500,"message":"An unexpected error occurred"}`.
2. The application log holds the real cause:

   ```text
   WARN  HHH000247: ErrorCode: 1142, SQLState: 42000
   WARN  DELETE command denied to user 'hr_app'@'localhost' for table 'salary_changes'
   ...
   delete sc1_0 from salary_changes sc1_0 where sc1_0.employee_id=?
   ```

3. `SHOW GRANTS FOR 'hr_app'@'localhost'` shows `SELECT, INSERT` on `salary_changes` —
   **`DELETE` is missing**.

### Root cause

Creating an employee writes two records: the `employee` row and its opening `HIRE` row in
`salary_changes`. Deleting that employee runs `DELETE FROM salary_changes` first (or the
foreign key blocks the employee delete). Without `DELETE` on the ledger table, the cleanup
step is refused, the transaction rolls back, and the API returns `500`.

The application code was correct. The business rule was correct. The **grant** was
incomplete.

### Fix

```sql
GRANT DELETE ON infoman1_week8.salary_changes TO 'hr_app'@'localhost';
```

The next request returned `204` without restarting the application and without
`FLUSH PRIVILEGES`.

### Prevention

- The matrix lists `DELETE` on `salary_changes` **with the reason**, so a reviewer does not
  "tidy" it away as an unnecessary grant.
- Test both sides of a create/delete pair after changing grants, not just the happy create.
- Map `1142` deliberately. A missing privilege is an operator error, not a bad request; the
  current generic `500` is safe but noisy. A `403` with a logged cause would be easier to
  diagnose without leaking SQL.

A second, smaller trap was checked in evidence 06: after `REVOKE`, the read failed with
`1142` only because no broader grant remained. Verifying `SHOW GRANTS` is part of the
diagnosis, not an optional extra.

---

## 8. Reproducing everything

```bash
# 1. Accounts and grants. Replace placeholders in a LOCAL copy only.
#    The committed file contains no password.
mysql -h 127.0.0.1 -P 3307 -u root < access_control.sql   # after substitution

# 2. Identity proof
mysql -h 127.0.0.1 -P 3307 -u hr_app    infoman1_week8 -e "SELECT USER(), CURRENT_USER(); SHOW GRANTS;"
mysql -h 127.0.0.1 -P 3307 -u hr_report infoman1_week8 -e "SELECT USER(), CURRENT_USER(); SHOW GRANTS;"

# 3. Application as the runtime account, schema validation on, spare port
export DB_URL='jdbc:mysql://127.0.0.1:3307/infoman1_week8?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC'
export DB_USER='hr_app'
export DB_PASSWORD='<set locally>'
java -jar target/taskmanager-0.0.1-SNAPSHOT.jar \
  --server.port=8081 --spring.jpa.hibernate.ddl-auto=validate

# 4. Denials and the report drill
#    See evidence 03, 05 and 06 for the exact statements.
```

Passwords were generated locally, passed to the MySQL client through `MYSQL_PWD` (an
environment variable, so it is not echoed in the command), and never written to this
repository, a screenshot, or a file under Git.

---

## 9. Evidence map

| File | What it proves |
| --- | --- |
| `evidence/01-identities.txt` | three separate sessions; `CURRENT_USER()` and `SHOW GRANTS` for each |
| `evidence/02-runtime-crud.txt` | live pool is `hr_app`; full CRUD, salary workflow, both `409` guards |
| `evidence/03-runtime-denials.txt` | `1142` for `CREATE TABLE` and `ALTER TABLE`; schema unchanged |
| `evidence/04-privilege-diagnosis.txt` | missing `DELETE` → `500` → log `1142` → `GRANT` → `204` |
| `evidence/05-report-account.txt` | `SHOW CREATE VIEW` definer; report read works; base tables and writes denied |
| `evidence/06-revoke-restore.txt` | revoke → denied from a new session → restore → works |
| `evidence/07-final-state.txt` | baseline 7/15/20, drift 0, both accounts restored and local-only |

---

## 10. What is still open

- **Branch relink.** The checkpoint currently points at `week14`. WEBDEV2 Week 15 (login,
  hashed passwords, roles) is the next deliverable; the link should move to `week15` once
  that branch exists.
- **Application users are not built yet.** This week separates database identities. Person-level
  roles still belong to the application layer and are not replaced by grants.
- **Transport is plain TCP on localhost.** Fine for a local assignment; a deployed database
  needs TLS (`useSSL=true`) and a private network. Host scoping already avoids `'%'`.
- **Password rotation is manual.** The template's `ALTER USER` makes a re-run deterministic,
  but rotating on a schedule is an operational task, not something this script does.
- **No audit of failed logins.** MySQL can log them; that is server configuration, outside
  this scope.
