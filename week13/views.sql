-- INFOMAN1 Week 13 - join-based view and report queries
-- Database: any database that already ran schema.sql and seed.sql
--
-- A normal SQL view stores a SELECT definition, not a copy of the rows. It is
-- evaluated against the current base tables every time it is queried, so an
-- UPDATE to `employee` or `salary_changes` is visible immediately without
-- recreating the view.
--
-- v_employee_salary joins all three domain tables:
--   employee  -> department       (which department the person works in)
--   employee  -> salary_changes   (LEFT JOIN, so a balance with no ledger row
--                                  still appears)
--
-- `drift` is the integrity check: cached salary minus the sum of the ledger.
-- It is 0.00 for every row when the two agree.
--
-- This view aggregates (COUNT, SUM), so it is a read-only report. CRUD belongs
-- on the base tables. A view is also not a security boundary: MySQL checks the
-- privileges of the definer/invoker, not "the view" as an object.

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

-- Report 1 - the joined report. This is the query used as evidence: the rows
-- must match what the application shows for the same employee.
SELECT employee_id, employee, department, job_title, current_salary, change_count, ledger_total, drift
FROM v_employee_salary
ORDER BY department, employee;

-- Report 2 - a report on top of the view. GROUP BY collapses the per-employee
-- rows into one row per department; SUM/COUNT then work on those groups.
SELECT department,
       COUNT(*)            AS employees,
       SUM(current_salary) AS payroll
FROM v_employee_salary
GROUP BY department
ORDER BY payroll DESC;

-- Report 3 - integrity check. WHERE filters individual rows before grouping;
-- HAVING filters groups after grouping. There is no GROUP BY here, so WHERE
-- is the right clause for "only rows that disagree".
SELECT employee_id, employee, current_salary, ledger_total, drift
FROM v_employee_salary
WHERE drift <> 0;

-- HAVING would be used to keep or drop whole groups, for example only the
-- departments whose total payroll exceeds 100000:
SELECT department, SUM(current_salary) AS payroll
FROM v_employee_salary
GROUP BY department
HAVING SUM(current_salary) > 100000
ORDER BY payroll DESC;
