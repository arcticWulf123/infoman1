-- Week 17 INFOMAN1 UAT - report account checks.
-- Run as wk17_report against infoman1_week17_source. The account may read only
-- v_employee_salary, which this file proves by using nothing else.

SELECT 'REPORT: totals after the release UAT' AS scenario;

SELECT COUNT(*)                       AS view_rows,
       ROUND(SUM(current_salary), 2)  AS payroll,
       ROUND(SUM(ledger_total), 2)    AS ledger_total,
       ROUND(SUM(drift), 2)           AS total_drift,
       ROUND(MAX(ABS(drift)), 2)      AS max_abs_drift
  FROM v_employee_salary;

SELECT department,
       COUNT(*)                      AS employees,
       ROUND(SUM(current_salary), 2) AS department_payroll
  FROM v_employee_salary
 GROUP BY department
 ORDER BY department;
