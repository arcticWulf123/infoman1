-- INFOMAN1 Week 14 - F2: CRUD and Reliable Transactions
-- transactions.sql - executable transaction scenarios for the HR / payroll domain.
--
-- Domain:   department 1 ---- * employee 1 ---- * salary_changes
-- Workflow: a salary change updates employee.salary (cached total) and appends
--           one salary_changes row (the ledger entry). Both writes must commit
--           together or not at all.
-- Invariant: employee.salary = SUM(salary_changes.amount_change) for every
--            employee. The view v_employee_salary exposes the difference as
--            `drift`; drift must be 0.00.
--
-- PREREQUISITES
--   1. A disposable database (never production, never the shared dev copy).
--        CREATE DATABASE infoman1_week14_check
--          CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
--   2. Run the F1 scripts in order into that database:
--        week13/schema.sql -> week13/seed.sql -> week13/views.sql
--   3. Seeded totals used below (employee 5, Anna Cruz, HR):
--        employee.salary            = 43650.00
--        salary_changes rows        = 1   (the opening HIRE row, 43650.00)
--
-- RUN
--   Get-Content -Raw transactions.sql |
--     & mysql -h 127.0.0.1 -P 3307 -u root --default-character-set=utf8mb4 `
--             -t infoman1_week14_check
--
--   (or, interactively: mysql> source transactions.sql)
--
-- This file contains no DROP DATABASE, no FOREIGN_KEY_CHECKS = 0 and no
-- production cleanup. Section 0 only resets the single demo employee (id 5)
-- to the seeded baseline so the whole file can be re-run and produce the same
-- expected numbers every time.

-- ===========================================================================
-- SECTION 0 - reset the demo employee to the seeded baseline (re-runnability)
-- ===========================================================================
-- Deletes ledger rows added by earlier runs and recomputes the cached total
-- from what is left, so the invariant is true before the scenarios start.
-- Expected after this section: salary 43650.00, 1 ledger row, drift 0.00.

START TRANSACTION;

DELETE FROM salary_changes
 WHERE employee_id = 5
   AND reason <> 'HIRE';

UPDATE employee e
   SET e.salary = (SELECT COALESCE(SUM(s.amount_change), 0)
                     FROM salary_changes s
                    WHERE s.employee_id = e.id)
 WHERE e.id = 5;

COMMIT;

SELECT 'section 0 - baseline' AS step,
       e.salary AS cached_salary,
       (SELECT COUNT(*) FROM salary_changes s WHERE s.employee_id = 5) AS ledger_rows,
       ROUND(e.salary - (SELECT COALESCE(SUM(s.amount_change), 0)
                           FROM salary_changes s WHERE s.employee_id = 5), 2) AS drift
  FROM employee e
 WHERE e.id = 5;
-- expected: 43650.00 | 1 | 0.00


-- ===========================================================================
-- SECTION A - SUCCESS: two writes, one commit
-- ===========================================================================
-- A raise of 1000.00. Statement 1 moves the cached salary, statement 2 appends
-- the ledger row that explains it. The row lock (FOR UPDATE) reserves the
-- employee row for the length of this transaction.
--
-- Expected inside the transaction: 44650.00 | 2 rows | ledger 44650.00 | 0.00
-- Expected after COMMIT:            the same values, now durable.

START TRANSACTION;

-- A1. Lock the row and read the current state.
SELECT e.id, e.salary AS cached_salary
  FROM employee e
 WHERE e.id = 5
   FOR UPDATE;

-- A2. Write 1 - move the cached total. The next statement reads how many rows
-- that UPDATE changed; the application treats anything other than 1 as failed.
-- Keep the comment here: a comment line between the UPDATE and ROW_COUNT()
-- makes the mysql client send an empty statement, which resets the counter.
UPDATE employee
   SET salary = salary + 1000.00
 WHERE id = 5;

SELECT ROW_COUNT() AS changed_rows;
-- expected: 1

-- A3. Write 2 - append the matching ledger row.
INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (5, 1000.00, 'RAISE', NOW(6));

-- A4. Both writes are visible inside the transaction and still consistent.
SELECT e.id,
       e.salary AS cached_salary,
       COUNT(s.id) AS ledger_rows,
       COALESCE(SUM(s.amount_change), 0) AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.id = 5
 GROUP BY e.id, e.salary;
-- expected: 5 | 44650.00 | 2 | 44650.00 | 0.00

COMMIT;

-- A5. After COMMIT the values survive the transaction and are visible to any
-- other connection (the evidence file verifies this from a second client).
SELECT e.id,
       e.salary AS cached_salary,
       COUNT(s.id) AS ledger_rows,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.id = 5
 GROUP BY e.id, e.salary;
-- expected: 5 | 44650.00 | 2 | 0.00


-- ===========================================================================
-- SECTION B - FAILURE AFTER THE FIRST WRITE: full rollback
-- ===========================================================================
-- The first write succeeds, the second write is rejected by the database
-- itself (reason 'PROMOTION' is outside the CHECK list, so MySQL raises
-- ERROR 3819). ROLLBACK then removes the first write.
--
-- Expected inside the transaction, between the two writes:
--   salary 45150.00 but ledger 44650.00 -> drift 500.00 (partial state)
-- Expected after ROLLBACK: back to 44650.00 | 2 rows | drift 0.00

START TRANSACTION;

-- B1. Write 1 - succeeds.
UPDATE employee
   SET salary = salary + 500.00
 WHERE id = 5;

SELECT e.salary AS cached_salary,
       COALESCE(SUM(s.amount_change), 0) AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.id = 5
 GROUP BY e.id, e.salary;
-- expected: 45150.00 | 44650.00 | 500.00  <- the partial state we must not keep

-- B2. Write 2 - fails. This is a real database error, not a simulated one.
INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (5, 500.00, 'PROMOTION', NOW(6));
-- expected: ERROR 3819 (HY000): Check constraint 'chk_salary_changes_reason'
--           is violated.

-- B3. Abandon the whole transaction, including the successful first write.
ROLLBACK;

SELECT e.salary AS cached_salary,
       COUNT(s.id) AS ledger_rows,
       COALESCE(SUM(s.amount_change), 0) AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.id = 5
 GROUP BY e.id, e.salary;
-- expected: 44650.00 | 2 | 44650.00 | 0.00  <- identical to the end of section A


-- ===========================================================================
-- SECTION C - SAVEPOINT: partial rollback versus full rollback
-- ===========================================================================
-- A savepoint marks a position INSIDE the current transaction. Rolling back to
-- it undoes only the work after the marker; the earlier writes stay. It does
-- not commit and it does not end the transaction.
--
-- C1 write 1+2: raise 200.00  -> salary 44850.00, 3 ledger rows
-- SAVEPOINT after_two_writes
-- C2 write 3+4: raise 300.00  -> salary 45150.00, 4 ledger rows
-- ROLLBACK TO SAVEPOINT       -> salary 44850.00, 3 ledger rows (C2 gone, C1 stays)
-- ROLLBACK                    -> salary 44650.00, 2 ledger rows (nothing kept)

START TRANSACTION;

-- C1. Two successful writes.
UPDATE employee
   SET salary = salary + 200.00
 WHERE id = 5;

INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (5, 200.00, 'RAISE', NOW(6));

SAVEPOINT after_two_writes;

-- C2. Two more writes on top of the savepoint.
UPDATE employee
   SET salary = salary + 300.00
 WHERE id = 5;

INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (5, 300.00, 'RAISE', NOW(6));

SELECT 'C2 - all four writes' AS step,
       e.salary AS cached_salary,
       COUNT(s.id) AS ledger_rows,
       COALESCE(SUM(s.amount_change), 0) AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.id = 5
 GROUP BY e.id, e.salary;
-- expected: 45150.00 | 4 | 45150.00 | 0.00

-- C3. Undo only the work after the savepoint. The transaction is still open.
ROLLBACK TO SAVEPOINT after_two_writes;

SELECT 'C3 - after ROLLBACK TO SAVEPOINT' AS step,
       e.salary AS cached_salary,
       COUNT(s.id) AS ledger_rows,
       COALESCE(SUM(s.amount_change), 0) AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.id = 5
 GROUP BY e.id, e.salary;
-- expected: 44850.00 | 3 | 44850.00 | 0.00
-- The 200.00 raise from C1 is still there; only C2 was undone.

-- C4. Now abandon the rest of the transaction.
ROLLBACK;

SELECT 'C4 - after full ROLLBACK' AS step,
       e.salary AS cached_salary,
       COUNT(s.id) AS ledger_rows,
       COALESCE(SUM(s.amount_change), 0) AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.id = 5
 GROUP BY e.id, e.salary;
-- expected: 44650.00 | 2 | 44650.00 | 0.00
-- The 200.00 raise from C1 is gone too: the savepoint kept it only until the
-- transaction ended, and ROLLBACK abandons the whole unit of work.


-- ===========================================================================
-- SECTION D - comparison table printed by the script itself
-- ===========================================================================
-- State at the end: section A committed +1000.00, sections B and C changed
-- nothing. This is the state a second connection must also see.

SELECT e.id,
       e.salary AS cached_salary,
       COUNT(s.id) AS ledger_rows,
       COALESCE(SUM(s.amount_change), 0) AS ledger_total,
       ROUND(e.salary - COALESCE(SUM(s.amount_change), 0), 2) AS drift
  FROM employee e
  LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.id = 5
 GROUP BY e.id, e.salary;
-- expected: 5 | 44650.00 | 2 | 44650.00 | 0.00
