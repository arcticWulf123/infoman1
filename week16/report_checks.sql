-- ===========================================================================
-- INFOMAN1 Week 16 - report-account checks
-- ===========================================================================
-- Account : webdev2_report@localhost (SELECT on v_employee_salary only)
-- Database: webdev2_week16_test
--
-- This file is run after verification.sql has committed C16A1 (salary
-- 4250.00, two ledger rows). The report account is a DIFFERENT connection and
-- a DIFFERENT identity, so these rows prove the commit is durable and visible
-- outside the writer's session - not just cached in it.
--
-- Hand-checkable totals for the seeded database:
--   seed salaries ............ 50,900.00
--   + C16A1 salary ...........  4,250.00
--   = view current_salary .... 55,150.00
--   view ledger_total ........ 55,150.00  (the invariant holds)
--   view rows ................ 9           (8 seed + C16A1)
-- ===========================================================================

SELECT CURRENT_USER() AS authenticated_as, DATABASE() AS current_db;

-- Whole-report totals: the two totals must be equal and drift must be 0.00.
SELECT COUNT(*)                            AS view_rows,
       ROUND(SUM(current_salary), 2)       AS total_current_salary,
       ROUND(SUM(ledger_total), 2)         AS total_ledger,
       ROUND(SUM(drift), 2)                AS total_drift,
       SUM(drift <> 0)                     AS drift_rows
  FROM v_employee_salary;
-- Expected: 9 | 55150.00 | 55150.00 | 0.00 | 0

-- Per-department subtotals, so the total can be recomputed by hand.
SELECT department,
       COUNT(*)                      AS employees,
       ROUND(SUM(current_salary), 2) AS payroll,
       ROUND(SUM(ledger_total), 2)   AS ledger_total,
       ROUND(SUM(drift), 2)          AS drift
  FROM v_employee_salary
 GROUP BY department
 ORDER BY department;

-- The newly committed employee, read through the join. The report account
-- cannot read `employee`, so the view is the only route - which is the point.
SELECT department, employee_id, employee, current_salary, change_count, ledger_total, drift
  FROM v_employee_salary
 WHERE current_salary = 4250.00;
-- Expected: Engineering | ... | Vera Valid | 4250.00 | 2 | 4250.00 | 0.00

-- Empty result: a department with no employees returns no rows at all, which
-- the application converts into its empty state.
SELECT department, employee_id, employee, current_salary
  FROM v_employee_salary
 WHERE department = 'Marketing';
-- Expected: zero rows (not a row of NULLs)
