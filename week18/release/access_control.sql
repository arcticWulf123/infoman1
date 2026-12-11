-- Week 17 release â€” least-privilege accounts, sanitized template
-- ---------------------------------------------------------------------------
-- This file is a TEMPLATE. It contains placeholders, never a real password.
-- Substitute them in a local copy and run that copy as a maintainer account.
-- Do not commit the substituted copy.
--
--   <DB_NAME>            the release database, e.g. infoman1_week17_source
--   <RUNTIME_USER>       the application account, e.g. wk17_runtime
--   <REPORT_USER>        the reporting account, e.g. wk17_report
--   <RUNTIME_PASSWORD>   the application account's password
--   <REPORT_PASSWORD>    the reporting account's password
--
-- Each installed database gets its own pair of account names. A restore target
-- must not reuse the source accounts: both installations revoke and re-grant,
-- so sharing a name would silently move the privileges to whichever database
-- was provisioned last.
--
-- The two accounts are release-specific. They are separate from the Week 15
-- development accounts (hr_app / hr_report), whose grants on infoman1_week8
-- are untouched.
--
-- WHY THESE GRANTS
--   * department / employee: normal CRUD
--   * salary_changes: SELECT, INSERT, DELETE but NO UPDATE
--       - the ledger is append-only; history cannot be silently rewritten
--       - DELETE is needed to remove an employee's HIRE row before the
--         employee row when the application allows the delete
--   * auth_user: SELECT only
--       - login reads users; provisioning is a maintainer step
--   * v_employee_salary: no grant to the runtime account
--       - the application never queries the report view
--   * no CREATE / ALTER / DROP / INDEX for either account
--       - the schema is installed from reviewed SQL, never by Hibernate
--
-- The report account is read-only AND view-scoped: even if a report query were
-- compromised, it cannot read the base tables or write anything.
--
-- EXECUTION ORDER: after schema.sql, the migration, seed.sql and views.sql.
-- ---------------------------------------------------------------------------

SET NAMES utf8mb4;

-- Runtime (application) identity --------------------------------------------
CREATE USER IF NOT EXISTS '<RUNTIME_USER>'@'localhost'
  IDENTIFIED BY '<RUNTIME_PASSWORD>';
ALTER USER '<RUNTIME_USER>'@'localhost'
  IDENTIFIED BY '<RUNTIME_PASSWORD>';
REVOKE ALL PRIVILEGES, GRANT OPTION FROM '<RUNTIME_USER>'@'localhost';

GRANT SELECT, INSERT, UPDATE, DELETE ON <DB_NAME>.department    TO '<RUNTIME_USER>'@'localhost';
GRANT SELECT, INSERT, UPDATE, DELETE ON <DB_NAME>.employee      TO '<RUNTIME_USER>'@'localhost';
GRANT SELECT, INSERT, DELETE         ON <DB_NAME>.salary_changes TO '<RUNTIME_USER>'@'localhost';
GRANT SELECT                         ON <DB_NAME>.auth_user      TO '<RUNTIME_USER>'@'localhost';

-- Reporting identity --------------------------------------------------------
CREATE USER IF NOT EXISTS '<REPORT_USER>'@'localhost'
  IDENTIFIED BY '<REPORT_PASSWORD>';
ALTER USER '<REPORT_USER>'@'localhost'
  IDENTIFIED BY '<REPORT_PASSWORD>';
REVOKE ALL PRIVILEGES, GRANT OPTION FROM '<REPORT_USER>'@'localhost';

GRANT SELECT ON <DB_NAME>.v_employee_salary TO '<REPORT_USER>'@'localhost';

-- Verification: run these after the grants and compare with the matrix.
SHOW GRANTS FOR '<RUNTIME_USER>'@'localhost';
SHOW GRANTS FOR '<REPORT_USER>'@'localhost';
