-- Week 17 release — fictional seed data, revision wk17-1
-- ---------------------------------------------------------------------------
-- Run AFTER schema.sql and the migration, against a fresh database. This file
-- contains only INSERT statements: no TRUNCATE, no DELETE, no DROP. Re-running
-- it fails on the fixed primary keys, which is safer than silently wiping a
-- database that may already contain work.
--
-- The data is entirely fictional. It is not a copy of the Week 8 development
-- rows. Every total below can be checked by hand:
--
--   departments ............ 6
--   employees .............. 8
--   ledger rows ............ 11   (8 HIRE + 3 post-hire)
--   cached payroll ......... 50,900.00
--   view rows / drift ...... 8 / 0.00
--   employees with history . 1, 3, 6 (delete must be refused)
--   empty department ....... Marketing
--
-- auth_user is deliberately left empty. Run the application's "provision"
-- profile with local passwords to create the reader and manager rows; no
-- password or BCrypt hash is committed.
-- ---------------------------------------------------------------------------

SET NAMES utf8mb4;

INSERT INTO department (id, name) VALUES
  (1, 'Engineering'),
  (2, 'Finance'),
  (3, 'HR'),
  (4, 'IT'),
  (5, 'Marketing'),
  (6, 'Sales');

-- salary = sum of that employee's ledger rows below.
INSERT INTO employee
  (id, emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  (1, 'E1001', 'Ada',          'Lovelace',   'Programmer',        7500.00, '2020-01-15', 'ACTIVE',   1),
  (2, 'E1002', 'Grace',        'Hopper',     'Systems Analyst',   6800.00, '2019-03-01', 'ACTIVE',   1),
  (3, 'E1003', 'Alan',         'Turing',     'Researcher',        7500.00, '2018-06-20', 'ON_LEAVE', 1),
  (4, 'F2001', 'Katherine',    'Johnson',    'Accountant',        5400.00, '2021-02-10', 'ACTIVE',   2),
  (5, 'H3001', 'Mary',         'Jackson',    'Recruiter',         4800.00, '2022-05-05', 'ACTIVE',   3),
  (6, 'I4001', 'Tim',          'Berners-Lee','Web Developer',     6500.00, '2017-09-01', 'ACTIVE',   4),
  (7, 'S6001', 'Margaret',     'Hamilton',   'Account Manager',   5900.00, '2020-11-11', 'ACTIVE',   6),
  (8, 'S6002', 'Barbara',      'Liskov',     'Sales Lead',        6500.00, '2019-07-07', 'INACTIVE', 6);

-- Opening HIRE row for every employee.
INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at) VALUES
  (1, 7000.00, 'HIRE', '2020-01-15 09:00:00.000000'),
  (2, 6800.00, 'HIRE', '2019-03-01 09:00:00.000000'),
  (3, 7200.00, 'HIRE', '2018-06-20 09:00:00.000000'),
  (4, 5400.00, 'HIRE', '2021-02-10 09:00:00.000000'),
  (5, 4800.00, 'HIRE', '2022-05-05 09:00:00.000000'),
  (6, 6100.00, 'HIRE', '2017-09-01 09:00:00.000000'),
  (7, 5900.00, 'HIRE', '2020-11-11 09:00:00.000000'),
  (8, 6500.00, 'HIRE', '2019-07-07 09:00:00.000000');

-- Post-hire history: these three employees must survive a delete attempt.
INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at) VALUES
  (1,  500.00, 'RAISE', '2021-01-15 09:00:00.000000'),
  (3,  300.00, 'BONUS', '2019-06-20 09:00:00.000000'),
  (6,  400.00, 'RAISE', '2018-09-01 09:00:00.000000');
