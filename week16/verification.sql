-- ===========================================================================
-- INFOMAN1 Week 16 - F4: database verification cases
-- ===========================================================================
-- Domain : the real HR/payroll schema from WEBDEV2 docs/week13/schema.sql
--          department 1 ---- * employee 1 ---- * salary_changes
-- Database: webdev2_week16_test (the disposable database built by
--          webdev2/docs/week16/test_db_setup.ps1). Never the live database.
-- Account : webdev2_test@localhost - the same restricted runtime account the
--          application uses. It can DML the three tables and SELECT auth_user;
--          it cannot read the report view, change the schema, or UPDATE the
--          append-only ledger (see 03-runtime-privilege-denials.txt).
-- Run     : verification.ps1 pipes this file into mysql with --force, because
--          several cases MUST fail. Each failure is labelled with its expected
--          MySQL error; the statement after it proves nothing was written.
-- Precondition: test_db_setup.ps1 has just rebuilt the seed:
--          6 departments, 8 employees, 11 ledger rows, view drift 0.00.
--
-- Money is exact DECIMAL(10,2); the invariant is
--   employee.salary = SUM(salary_changes.amount_change)
-- and the view exposes the difference as `drift`. Every case below keeps or
-- deliberately breaks that invariant in a controlled way.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 0. Identity and starting state
-- ---------------------------------------------------------------------------
SELECT CURRENT_USER() AS authenticated_as,
       DATABASE()       AS current_db,
       VERSION()        AS server_version;

SELECT 'C0 baseline' AS case_id,
       (SELECT COUNT(*) FROM department)     AS departments,
       (SELECT COUNT(*) FROM employee)       AS employees,
       (SELECT COUNT(*) FROM salary_changes) AS ledger_rows,
       (SELECT ROUND(SUM(salary), 2) FROM employee) AS cached_total;
-- Expected: 6 | 8 | 11 | 50900.00

-- ---------------------------------------------------------------------------
-- 1. C1 - valid create: two writes, one commit
--    The opening HIRE row must explain the starting salary exactly.
-- ---------------------------------------------------------------------------
START TRANSACTION;

INSERT INTO employee
  (emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  ('C16A1', 'Vera', 'Valid', 'Analyst', 4000.00, '2024-02-01', 'ACTIVE', 1);
SELECT ROW_COUNT() AS employee_rows_written, LAST_INSERT_ID() AS new_employee_id;
-- Expected: 1 | a new id

INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
SELECT id, 4000.00, 'HIRE', '2024-02-01 09:00:00.000000'
  FROM employee
 WHERE emp_code = 'C16A1';
SELECT ROW_COUNT() AS hire_rows_written;
-- Expected: 1

SELECT 'C1 inside the transaction' AS phase,
       e.id,
       e.emp_code,
       e.salary                       AS cached_salary,
       COUNT(s.id)                    AS ledger_rows,
       COALESCE(SUM(s.amount_change), 0) AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.emp_code = 'C16A1'
 GROUP BY e.id, e.emp_code, e.salary;
-- Expected inside an open transaction: 4000.00 | 1 | 4000.00 | 0.00

COMMIT;

SELECT 'C1 after COMMIT' AS phase,
       e.id,
       e.emp_code,
       e.salary                       AS cached_salary,
       COUNT(s.id)                    AS ledger_rows,
       COALESCE(SUM(s.amount_change), 0) AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.emp_code = 'C16A1'
 GROUP BY e.id, e.emp_code, e.salary;
-- Expected after COMMIT: the same values, now durable.

-- ---------------------------------------------------------------------------
-- 2. C3 - valid update: append a RAISE and move the cached salary together
-- ---------------------------------------------------------------------------
START TRANSACTION;

UPDATE employee SET salary = salary + 250.00 WHERE emp_code = 'C16A1';
SELECT ROW_COUNT() AS employee_rows_updated;
-- Expected: 1

INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
SELECT id, 250.00, 'RAISE', NOW(6) FROM employee WHERE emp_code = 'C16A1';
SELECT ROW_COUNT() AS raise_rows_written;
-- Expected: 1

COMMIT;

SELECT 'C3 after the raise' AS case_id,
       e.emp_code,
       e.salary                       AS cached_salary,
       COUNT(s.id)                    AS ledger_rows,
       COALESCE(SUM(s.amount_change), 0) AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.emp_code = 'C16A1'
 GROUP BY e.id, e.emp_code, e.salary;
-- Expected: 4250.00 | 2 | 4250.00 | 0.00

-- ---------------------------------------------------------------------------
-- 3. C4 - valid delete: remove the child row first, then the parent
--    Order matters: the foreign key refuses the parent while a child exists.
-- ---------------------------------------------------------------------------
START TRANSACTION;

INSERT INTO employee
  (emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  ('C16A2', 'Del', 'Eted', 'Tester', 3000.00, '2024-02-02', 'ACTIVE', 1);
SELECT LAST_INSERT_ID() AS delete_candidate_id, ROW_COUNT() AS employee_rows_written;
SET @del_id = LAST_INSERT_ID();

INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (@del_id, 3000.00, 'HIRE', NOW(6));
SELECT ROW_COUNT() AS ledger_rows_written;

DELETE FROM salary_changes WHERE employee_id = @del_id;
SELECT ROW_COUNT() AS ledger_rows_deleted;
-- Expected: 1

DELETE FROM employee WHERE id = @del_id;
SELECT ROW_COUNT() AS employee_rows_deleted;
-- Expected: 1

COMMIT;

SELECT 'C4 remaining rows' AS case_id, COUNT(*) AS rows_left
  FROM employee WHERE emp_code = 'C16A2';
-- Expected: 0

-- ---------------------------------------------------------------------------
-- 4. C5-C9 - rejected input, each expected to fail
--    These run OUTSIDE a transaction: a rejected statement writes nothing, so
--    the next SELECT is the proof. With --force the client continues.
-- ---------------------------------------------------------------------------

-- C5 expected: ERROR 1364 - the NOT NULL salary column has no default.
INSERT INTO employee
  (emp_code, first_name, last_name, job_title, hire_date, status, department_id)
VALUES
  ('C16R1', 'No', 'Salary', 'Tester', '2024-01-01', 'ACTIVE', 1);
SELECT 'C5 rows written' AS case_id, COUNT(*) AS rows_found
  FROM employee WHERE emp_code = 'C16R1';
-- Expected: 0

-- C6a expected: ERROR 3819 - chk_employee_status rejects an unknown status.
INSERT INTO employee
  (emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  ('C16R2', 'Bad', 'Status', 'Tester', 1000.00, '2024-01-01', 'RETIRED', 1);
SELECT 'C6a rows written' AS case_id, COUNT(*) AS rows_found
  FROM employee WHERE emp_code = 'C16R2';
-- Expected: 0

-- C6b expected: ERROR 3819 - chk_salary_changes_reason rejects 'GIFT'.
INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (1, 100.00, 'GIFT', NOW(6));
SELECT 'C6b rows written' AS case_id, COUNT(*) AS rows_found
  FROM salary_changes WHERE employee_id = 1 AND reason = 'GIFT';
-- Expected: 0

-- C7 expected: ERROR 1062 - uk_employee_emp_code rejects a duplicate.
INSERT INTO employee
  (emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  ('E1001', 'Dup', 'Code', 'Tester', 1000.00, '2024-01-01', 'ACTIVE', 1);
SELECT 'C7 employees with E1001' AS case_id, COUNT(*) AS rows_found
  FROM employee WHERE emp_code = 'E1001';
-- Expected: exactly 1 (the seed row; the duplicate changed nothing)

-- C8 expected: ERROR 1452 - department 999 does not exist.
INSERT INTO employee
  (emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  ('C16R3', 'No', 'Dept', 'Tester', 1000.00, '2024-01-01', 'ACTIVE', 999);
SELECT 'C8 rows written' AS case_id, COUNT(*) AS rows_found
  FROM employee WHERE emp_code = 'C16R3';
-- Expected: 0

-- C9 expected: ERROR 1451 - employee 1 still has ledger rows, so the foreign
-- key refuses to delete the parent. This is the database floor under the
-- service's "has salary history" rule (the service returns 409 before SQL).
DELETE FROM employee WHERE id = 1;
SELECT 'C9 employee 1 survives' AS case_id, COUNT(*) AS rows_found
  FROM employee WHERE id = 1;
-- Expected: 1

-- ---------------------------------------------------------------------------
-- 5. C10 - missing record and empty result
--    A missing id is not an error at SQL level: it is zero matching rows.
--    The service is what turns zero rows into a 404 for the API.
-- ---------------------------------------------------------------------------
SELECT 'C10 missing employee' AS case_id, COUNT(*) AS rows_found
  FROM employee WHERE id = -1;

SELECT 'C10 empty department' AS case_id, COUNT(*) AS rows_found
  FROM employee WHERE department_id = 5;   -- Marketing has no employees in the seed

UPDATE employee SET salary = salary WHERE id = -1;
SELECT ROW_COUNT() AS update_rows_matched;
-- Expected: 0

DELETE FROM employee WHERE id = -1;
SELECT ROW_COUNT() AS delete_rows_matched;
-- Expected: 0

-- ---------------------------------------------------------------------------
-- 6. C10b - the invariant is enforced by the application, not by the schema
--    The DB accepts a negative ledger row without touching employee.salary,
--    which would create drift. Inside the transaction drift is 100.00;
--    ROLLBACK proves the check is ours to make, not the table's.
-- ---------------------------------------------------------------------------
START TRANSACTION;

INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (2, -100.00, 'DEDUCTION', NOW(6));
SELECT ROW_COUNT() AS negative_rows_accepted;

SELECT 'C10b drift inside the transaction' AS case_id,
       e.salary AS cached_salary,
       SUM(s.amount_change) AS ledger_total,
       ROUND(e.salary - SUM(s.amount_change), 2) AS drift
  FROM employee e
  JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.id = 2
 GROUP BY e.id, e.salary;
-- Expected: 6800.00 | 6700.00 | 100.00

ROLLBACK;

SELECT 'C10b drift after ROLLBACK' AS case_id,
       e.salary AS cached_salary,
       SUM(s.amount_change) AS ledger_total,
       ROUND(e.salary - SUM(s.amount_change), 2) AS drift
  FROM employee e
  JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.id = 2
 GROUP BY e.id, e.salary;
-- Expected: 6800.00 | 6800.00 | 0.00

-- ---------------------------------------------------------------------------
-- 7. C12 - rollback after the first write (the important case)
--    The test trigger trg_week16_fail_hire rejects the ledger amount
--    999999.99. Employee uses an IDENTITY id, so the employee INSERT happens
--    BEFORE the ledger INSERT. The trigger counts the employee row it can see
--    inside the open transaction and puts that count in the error message:
--      employee_rows=1
--    That number is the proof the failure came after the first write, not
--    before it. ROLLBACK must then leave neither table with a row.
-- ---------------------------------------------------------------------------
START TRANSACTION;

INSERT INTO employee
  (emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  ('FAIL2', 'Forced', 'Failure', 'Tester', 999999.99, '2024-03-01', 'ACTIVE', 1);
SELECT LAST_INSERT_ID() AS employee_id_written, ROW_COUNT() AS employee_rows_written;
SET @fail_id = LAST_INSERT_ID();
-- Expected: a new id | 1

-- C12 expected: ERROR 1644 (45000) - week16 forced failure after employee
-- insert; employee_rows=1
INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (@fail_id, 999999.99, 'HIRE', NOW(6));

ROLLBACK;

SELECT 'C12 after ROLLBACK' AS case_id,
       (SELECT COUNT(*) FROM employee WHERE id = @fail_id)        AS employee_rows,
       (SELECT COUNT(*) FROM salary_changes WHERE employee_id = @fail_id) AS ledger_rows;
-- Expected: 0 | 0

SELECT 'C12 magic salary anywhere' AS case_id, COUNT(*) AS rows_found
  FROM employee WHERE salary = 999999.99;
-- Expected: 0

-- ---------------------------------------------------------------------------
-- 8. State after the cases (the report account reads the committed result)
--    C16A1 remains on purpose: verification.ps1 points the report account at
--    the view to prove the commit is visible across accounts, then cleans up.
-- ---------------------------------------------------------------------------
SELECT 'C-final before cleanup' AS case_id,
       (SELECT COUNT(*) FROM department)     AS departments,
       (SELECT COUNT(*) FROM employee)       AS employees,
       (SELECT COUNT(*) FROM salary_changes) AS ledger_rows;
-- Expected: 6 | 9 | 13  (seed 8/11 + C16A1 employee and two ledger rows)
