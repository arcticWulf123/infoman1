-- INFOMAN1 / WEBDEV2 Week 17 release — schema revision wk17-1
-- ---------------------------------------------------------------------------
-- WHAT THIS FILE IS
--   The reviewed, clean-install DDL for the HR / payroll release. It creates
--   the three domain tables and the application's auth_user table. It does
--   NOT create, drop or select a database, and it does NOT drop or truncate
--   existing objects. Run it against a NEW EMPTY database.
--
-- WHO RUNS IT
--   The maintainer / schema owner, before the application starts. The runtime
--   account (wk17_runtime) has no DDL privileges and never runs this file.
--
-- EXECUTION ORDER (see release/execution_order.md)
--   1. schema.sql
--   2. migrations/001_add_salary_changes_employee_changed.sql
--   3. seed.sql
--   4. views.sql
--   5. access_control.sql
--
-- SAFETY
--   If the database already has these tables, CREATE TABLE fails loudly rather
--   than overwriting data. There is no unconditional reset here on purpose.
--   For a disposable local reset, drop the disposable database explicitly and
--   create it again (documented in setup.md).
--
-- COMPATIBILITY
--   Object names, column names and constraints match WEBDEV2 branch week17 and
--   the Week 13 schema. The only additive change is the migration in step 2.
-- ---------------------------------------------------------------------------

SET NAMES utf8mb4;

-- 1. Departments ------------------------------------------------------------
CREATE TABLE department (
  id   BIGINT       NOT NULL AUTO_INCREMENT,
  name VARCHAR(255) NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uk_department_name (name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- 2. Employees --------------------------------------------------------------
-- salary is the cached current value. The ledger below explains it.
CREATE TABLE employee (
  id            BIGINT        NOT NULL AUTO_INCREMENT,
  emp_code      CHAR(5)       NOT NULL,
  first_name    VARCHAR(50)   NOT NULL,
  last_name     VARCHAR(50)   NOT NULL,
  job_title     VARCHAR(40)   NOT NULL,
  salary        DECIMAL(10,2) NOT NULL,
  hire_date     DATE          NOT NULL,
  status        VARCHAR(20)   NOT NULL DEFAULT 'ACTIVE',
  department_id BIGINT        NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uk_employee_emp_code (emp_code),
  KEY idx_employee_department (department_id),
  CONSTRAINT fk_employee_department
    FOREIGN KEY (department_id) REFERENCES department (id),
  CONSTRAINT chk_employee_status
    CHECK (status IN ('ACTIVE', 'ON_LEAVE', 'INACTIVE'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- 3. Salary changes ---------------------------------------------------------
-- Append-only ledger: the runtime account gets SELECT, INSERT, DELETE but no
-- UPDATE. A correction is a new row, not a rewrite of history.
CREATE TABLE salary_changes (
  id            BIGINT        NOT NULL AUTO_INCREMENT,
  employee_id   BIGINT        NOT NULL,
  amount_change DECIMAL(10,2) NOT NULL,
  reason        VARCHAR(20)   NOT NULL,
  changed_at    DATETIME(6)   NOT NULL,
  PRIMARY KEY (id),
  KEY idx_salary_changes_employee (employee_id),
  CONSTRAINT fk_salary_changes_employee
    FOREIGN KEY (employee_id) REFERENCES employee (id),
  CONSTRAINT chk_salary_changes_reason
    CHECK (reason IN ('HIRE', 'RAISE', 'BONUS', 'DEDUCTION', 'ADJUSTMENT'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- 4. Application users ------------------------------------------------------
-- Passwords are BCrypt hashes, created by the one-off "provision" profile,
-- never by seed.sql. The runtime account may SELECT this table so login works;
-- it may not create or promote users.
CREATE TABLE auth_user (
  id            BIGINT       NOT NULL AUTO_INCREMENT,
  username      VARCHAR(50)  NOT NULL,
  password_hash VARCHAR(68)  NOT NULL,
  role          VARCHAR(20)  NOT NULL,
  enabled       BOOLEAN      NOT NULL DEFAULT TRUE,
  created_at    DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  PRIMARY KEY (id),
  UNIQUE KEY uk_auth_user_username (username),
  CONSTRAINT chk_auth_user_role CHECK (role IN ('READER', 'MANAGER'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
