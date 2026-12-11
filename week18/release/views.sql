-- Week 17 release — report view, revision wk17-1
-- ---------------------------------------------------------------------------
-- Run after seed.sql. This is the same definition as Week 13: the view joins
-- the three tables and exposes `drift` = employee.salary - SUM(ledger), so a
-- broken cached total is visible on every read.
--
-- CREATE OR REPLACE makes the file safe to re-apply when the view definition
-- is versioned; it replaces only the view, never a table or data.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE VIEW v_employee_salary AS
SELECT d.name                                   AS department,
       e.id                                     AS employee_id,
       CONCAT(e.first_name, ' ', e.last_name)   AS employee,
       e.job_title                              AS job_title,
       e.status                                 AS status,
       e.salary                                 AS current_salary,
       COUNT(s.id)                              AS change_count,
       COALESCE(SUM(s.amount_change), 0)        AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
FROM employee e
JOIN department d     ON d.id = e.department_id
LEFT JOIN salary_changes s ON s.employee_id = e.id
GROUP BY e.id, d.name, e.first_name, e.last_name, e.job_title, e.status, e.salary;
