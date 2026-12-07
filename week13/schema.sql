-- INFOMAN1 Week 13 - Connected Database Foundation and Views
-- Project: HR / payroll directory (shared with the WEBDEV2 final project)
-- Database: infoman1_week8 (development) - this file is database-agnostic;
--           run it against whichever database you are building.
-- Server:   MySQL 9.7.2, InnoDB, CHECK constraints enforced (MySQL 8.0.16+).
--
-- Execution order:
--   1. schema.sql   (this file) - tables and constraints only
--   2. seed.sql                 - fictional data, parent before child
--   3. views.sql                - v_employee_salary and the report queries
--
-- This file owns the schema. Hibernate does not: the Spring Boot application
-- runs with spring.jpa.hibernate.ddl-auto=none, so nothing here is generated
-- or silently reverted at startup.
--
-- The three tables are related:
--   department 1 ---- * employee 1 ---- * salary_changes
--
-- `department` and `employee` replace the Week 8 tables of the same name.
-- Week 8's denormalized source table `employee_week8_backup` is not used by
-- this schema or by seed.sql, so a fresh database needs only these three files.

SET FOREIGN_KEY_CHECKS = 0;
DROP VIEW IF EXISTS v_employee_salary;
DROP TABLE IF EXISTS salary_changes;
DROP TABLE IF EXISTS employee;
DROP TABLE IF EXISTS department;
SET FOREIGN_KEY_CHECKS = 1;

-- 1. department - parent table.
--    `name` is UNIQUE: two departments cannot share a name. That is a real
--    business rule, not a display preference.
CREATE TABLE department (
  id   BIGINT       NOT NULL AUTO_INCREMENT,
  name VARCHAR(255) NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uk_department_name (name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- 2. employee - child of department.
--    - emp_code is UNIQUE: the payroll code identifies one person.
--    - salary is DECIMAL, never FLOAT: exact cents, no rounding drift.
--    - hire_date is DATE: a day, not a timestamp.
--    - department_id is the foreign key; the index keeps department filters and
--      the FK check cheap.
--    - status is constrained to the three values the application understands.
--    Every column except the generated id is required, so there is no way to
--    store an employee without a code, salary, hire date or department.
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

-- 3. salary_changes - append-only ledger, child of employee.
--    employee.salary is the cached current total; this table explains how it
--    got there. `reason` is constrained to the five values the application
--    writes; HIRE is the opening row created with the employee.
--    changed_at is DATETIME(6) so two changes on the same day keep their order.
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
