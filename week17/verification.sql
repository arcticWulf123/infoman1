-- Week 17 INFOMAN1 UAT - database-level scenarios.
-- ---------------------------------------------------------------------------
-- Run as wk17_runtime against infoman1_week17_source. Every write below is
-- inside a transaction that ends in ROLLBACK, so the release data is unchanged.
-- mysql must be started with --force: the refusal cases are expected errors and
-- the next statement (ROLLBACK) still has to run.
--
-- Scenarios:
--   1. create + read + update, then roll back
--   2. delete policy: a history employee is refused; a HIRE-only employee is
--      removed ledger-first, inside the transaction, then rolled back
--   3. atomic workflow: a failure after the employee insert leaves nothing
--   4. report view is verified separately as wk17_report
--
-- Marker codes Q17A/Q17B/Q17C are not in the release seed.
-- ---------------------------------------------------------------------------

SELECT 'CASE 1: create, read, update (rolled back)' AS scenario;

START TRANSACTION;

INSERT INTO employee
  (emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  ('Q17A', 'Query', 'Candidate', 'Tester', 4321.00, '2024-07-01', 'ACTIVE', 1);

SET @q17a := LAST_INSERT_ID();

INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (@q17a, 4321.00, 'HIRE', NOW(6));

SELECT id, emp_code, first_name, last_name, job_title, salary, status
  FROM employee WHERE id = @q17a;

UPDATE employee SET job_title = 'Tester II', status = 'ON_LEAVE' WHERE id = @q17a;

SELECT id, emp_code, job_title, status
  FROM employee WHERE id = @q17a;

SELECT COUNT(*) AS q17a_ledger_rows
  FROM salary_changes WHERE employee_id = @q17a;

ROLLBACK;

SELECT COUNT(*) AS q17a_rows_after_rollback
  FROM employee WHERE emp_code = 'Q17A';


SELECT 'CASE 2: delete policy' AS scenario;

START TRANSACTION;

-- (a) Employee 1 has post-hire history. The foreign key refuses the delete.
DELETE FROM employee WHERE id = 1;

-- (b) A HIRE-only employee can be removed, but only ledger row first.
INSERT INTO employee
  (emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  ('Q17B', 'Delete', 'Candidate', 'Temp', 2000.00, '2024-08-01', 'ACTIVE', 2);

SET @q17b := LAST_INSERT_ID();

INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (@q17b, 2000.00, 'HIRE', NOW(6));

DELETE FROM salary_changes WHERE employee_id = @q17b;
DELETE FROM employee WHERE id = @q17b;

SELECT COUNT(*) AS q17b_rows_after_delete
  FROM employee WHERE emp_code = 'Q17B';

ROLLBACK;

SELECT COUNT(*) AS q17b_rows_after_rollback
  FROM employee WHERE emp_code = 'Q17B';


SELECT 'CASE 3: atomic workflow, forced failure after the first write' AS scenario;

SELECT COUNT(*) AS employees_before_rollback FROM employee;

START TRANSACTION;

INSERT INTO employee
  (emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  ('Q17C', 'Should', 'Vanish', 'Rollback', 999999.99, '2024-09-01', 'ACTIVE', 1);

SET @q17c := LAST_INSERT_ID();

-- trg_week17_uat_fail_hire raises SQLSTATE 45000 for exactly this amount,
-- after the employee row already exists inside the open transaction.
INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (@q17c, 999999.99, 'HIRE', NOW(6));

ROLLBACK;

SELECT COUNT(*) AS employees_after_rollback FROM employee;
SELECT COUNT(*) AS q17c_rows_after_rollback
  FROM employee WHERE emp_code IN ('Q17C', 'Q17B', 'Q17A');
