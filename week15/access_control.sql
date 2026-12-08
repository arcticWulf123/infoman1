-- =====================================================================
-- INFOMAN1 Week 15 - F3: Database Accounts and Least Privilege
-- Project: HR / payroll directory (continues the Week 13 schema)
--
-- WHO RUNS THIS: a MySQL administrator (the maintainer), for example
-- `root` connected locally. NEVER the application, and never a browser.
--
-- WHAT IT DOES: creates two limited accounts, gives each one only the
-- privileges its job needs, and shows the result. It does not create,
-- drop or alter any table, and it never drops an existing account.
--
-- DATABASE: infoman1_week8, the same development database the Spring Boot
-- application uses. It must already contain the Week 13 objects. If it
-- does not, load them first, in this order:
--     schema.sql  ->  seed.sql  ->  views.sql
-- To rehearse in an isolated copy instead, rebuild a fresh database from
-- those three files and replace the database name in sections 0 and 3-5.
--
-- PASSWORDS: this file is committed with PLACEHOLDERS. Replace them in a
-- local copy before running, and never commit or screenshot the result.
-- PowerShell example (run from this folder):
--
--     $sql = Get-Content .\access_control.sql -Raw
--     $sql = $sql.Replace('<RUNTIME_PASSWORD>', $runtimePw)
--     $sql = $sql.Replace('<REPORT_PASSWORD>',  $reportPw)
--     $sql | & "C:\Program Files\MySQL\MySQL Server 9.7\bin\mysql.exe" `
--                -h 127.0.0.1 -P 3307 -u root -p
--
-- The password is typed at the prompt, so it never appears in the shell
-- history or in this file.
--
-- THREE IDENTITIES, NEVER MIXED
--   maintainer  you, as root ......... owns the schema (DDL, accounts)
--   runtime     hr_app@localhost ..... the Spring Boot connection
--   report      hr_report@localhost .. read-only reporting connection
--
-- Both limited accounts are 'localhost' only. '%' would let the same
-- username connect from any machine that can reach port 3307 - a much
-- larger door than this assignment needs.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Preflight - stop if the schema is missing or you are not an admin.
--    Run these SELECTs and read the output before continuing.
-- ---------------------------------------------------------------------
SELECT CURRENT_USER() AS connected_as, VERSION() AS server_version;

SELECT TABLE_NAME, TABLE_TYPE
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = 'infoman1_week8'
ORDER BY TABLE_TYPE, TABLE_NAME;
-- Expected: department, employee, salary_changes (BASE TABLE)
--           v_employee_salary (VIEW)

-- ---------------------------------------------------------------------
-- 1. Accounts
--    MySQL 8+ separates CREATE USER from GRANT: an account can exist with
--    no privileges at all, which is exactly how we start.
--    CREATE USER IF NOT EXISTS keeps a re-run harmless; ALTER USER makes
--    the password deterministic instead of silently keeping an old one.
-- ---------------------------------------------------------------------
CREATE USER IF NOT EXISTS 'hr_app'@'localhost'
  IDENTIFIED BY '<RUNTIME_PASSWORD>';
ALTER USER 'hr_app'@'localhost'
  IDENTIFIED BY '<RUNTIME_PASSWORD>';

CREATE USER IF NOT EXISTS 'hr_report'@'localhost'
  IDENTIFIED BY '<REPORT_PASSWORD>';
ALTER USER 'hr_report'@'localhost'
  IDENTIFIED BY '<REPORT_PASSWORD>';

-- ---------------------------------------------------------------------
-- 2. Start from a clean privilege slate for THESE TWO ACCOUNTS ONLY.
--    This removes old grants so a re-run converges on the matrix below.
--    It does not drop the accounts, and it does not touch other users.
-- ---------------------------------------------------------------------
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'hr_app'@'localhost';
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'hr_report'@'localhost';

-- ---------------------------------------------------------------------
-- 3. Permission matrix (write it before granting, not after)
--
--    Object               hr_app                    hr_report   maintainer
--    ------------------   -----------------------   ---------   ----------
--    department           SELECT INSERT UPDATE DEL   -           all + DDL
--    employee             SELECT INSERT UPDATE DEL   -           all + DDL
--    salary_changes       SELECT INSERT DELETE       -           all + DDL
--    v_employee_salary    -                          SELECT      owner
--    CREATE/ALTER/DROP    denied                     denied      allowed
--
--    Why each entry is what it is:
--
--    * department / employee: the app has full CRUD screens for both.
--    * salary_changes: SELECT (history endpoint), INSERT (a raise writes
--      one row), DELETE (deleting an employee removes its opening HIRE
--      row first). There is deliberately NO UPDATE: the ledger is
--      append-only, so no application code path ever rewrites history.
--    * v_employee_salary: the app itself does not query the view, so
--      hr_app gets nothing here. The report account reads the view only.
--    * No CREATE/ALTER/DROP anywhere: the runtime account must not be
--      able to change the schema it depends on. Schema changes are the
--      maintainer's job.
-- ---------------------------------------------------------------------

-- 3a. Runtime account - application data only.
GRANT SELECT, INSERT, UPDATE, DELETE
  ON infoman1_week8.department
  TO 'hr_app'@'localhost';

GRANT SELECT, INSERT, UPDATE, DELETE
  ON infoman1_week8.employee
  TO 'hr_app'@'localhost';

GRANT SELECT, INSERT, DELETE
  ON infoman1_week8.salary_changes
  TO 'hr_app'@'localhost';

-- 3b. Report account - one approved report, nothing else.
--     The view's default SQL SECURITY DEFINER means MySQL checks the
--     DEFINER's rights on employee/department, not the report user's.
--     That is why hr_report needs no SELECT on the base tables.
GRANT SELECT
  ON infoman1_week8.v_employee_salary
  TO 'hr_report'@'localhost';

-- ---------------------------------------------------------------------
-- 4. Show the result. Read these rows; they are the real contract.
--    (SHOW GRANTS never prints passwords.)
-- ---------------------------------------------------------------------
SHOW GRANTS FOR 'hr_app'@'localhost';
SHOW GRANTS FOR 'hr_report'@'localhost';

-- ---------------------------------------------------------------------
-- 5. REVOKE / RESTORE drill
--    Run step 5a, RECONNECT as hr_report and try the read, then run 5b.
--    Do not paste 5a and 5b into one batch: you want to observe the
--    denied state in between. The file as a whole ends restored.
--
--    A revoke only removes the privilege if no broader grant also
--    supplies it. After 5a, SHOW GRANTS FOR 'hr_report'@'localhost'
--    must no longer list the view, or the read will still succeed.
-- ---------------------------------------------------------------------

-- 5a. Revoke the report read:
-- REVOKE SELECT ON infoman1_week8.v_employee_salary
--   FROM 'hr_report'@'localhost';

-- 5b. Restore exactly the same privilege:
-- GRANT SELECT ON infoman1_week8.v_employee_salary
--   TO 'hr_report'@'localhost';

-- ---------------------------------------------------------------------
-- 6. Deliberate cleanup only (NOT part of normal operation)
--    Dropping an account destroys its grants and can break a running
--    application, so this is left commented out on purpose. Never run it
--    just to "reset": re-running sections 1-3 is the safe reset.
--
-- DROP USER IF EXISTS 'hr_app'@'localhost';
-- DROP USER IF EXISTS 'hr_report'@'localhost';
-- ---------------------------------------------------------------------
