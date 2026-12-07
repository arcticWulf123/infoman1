-- INFOMAN1 Week 13 - fictional seed data for the HR / payroll domain.
--
-- Run after schema.sql and before views.sql.
-- Every row below is invented for this exercise. Nothing is real personal data.
--
-- Deterministic: the script truncates the data tables and inserts fixed ids,
-- so running it twice on the same schema produces the same database.
-- Order is parent before child: department -> employee -> salary_changes.
--
-- 7 departments, 15 employees, 20 ledger rows.
-- IT (1) and Marketing (5) deliberately have no employees: a department can
-- exist on its own, and they provide the empty-filter test case.
-- Every employee's salary equals the SUM of that employee's ledger rows;
-- v_employee_salary.drift proves it (0.00 for every row).
--
-- employee_week8_backup from Week 8 is NOT used here: this file is
-- self-contained so the database can be rebuilt on any machine.

SET FOREIGN_KEY_CHECKS = 0;
TRUNCATE TABLE salary_changes;
TRUNCATE TABLE employee;
TRUNCATE TABLE department;
SET FOREIGN_KEY_CHECKS = 1;

-- 1. Departments (parent)

INSERT INTO `department` (`id`, `name`) VALUES (1,'IT');
INSERT INTO `department` (`id`, `name`) VALUES (2,'Sales');
INSERT INTO `department` (`id`, `name`) VALUES (3,'HR');
INSERT INTO `department` (`id`, `name`) VALUES (4,'Finance');
INSERT INTO `department` (`id`, `name`) VALUES (5,'Marketing');
INSERT INTO `department` (`id`, `name`) VALUES (6,'Support');
INSERT INTO `department` (`id`, `name`) VALUES (7,'Engineering');

-- 2. Employees (child of department)

INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (1,'E2951','Mario','Gutierrez','Sales Manager',107500.00,'2022-05-20','ACTIVE',2);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (2,'E6234','Rico','Jimenez','Sales Manager',131050.00,'2026-08-03','ACTIVE',2);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (3,'E9233','Mavis','Santos','Account Manager',47400.00,'2020-12-27','ACTIVE',2);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (4,'E2606','Bianca','Velasquez','HR Specialist',53250.00,'2026-09-04','INACTIVE',3);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (5,'E4931','Anna','Cruz','Recruiter',43650.00,'2025-12-28','ACTIVE',3);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (6,'E9042','Isabel','Cruz','HR Specialist',35300.00,'2019-02-26','ACTIVE',3);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (7,'E2322','Marisol','Dela Cruz','Financial Analyst',57150.00,'2016-06-12','ACTIVE',4);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (8,'E2814','Daniel','Chua','Finance Manager',134350.00,'2017-01-13','INACTIVE',4);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (9,'E8367','Ana','Gomez','Finance Manager',153650.00,'2024-08-15','ACTIVE',4);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (10,'E4444','Mavis','Perez','Support Specialist',47350.00,'2020-12-31','ON_LEAVE',6);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (11,'E5706','Elena','Navarro','Support Lead',59750.00,'2019-01-24','ACTIVE',6);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (12,'E9032','Leo','Tolentino','Support Specialist',40500.00,'2019-03-29','ACTIVE',6);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (13,'E4658','Olivia','Navarro','QA Analyst',54500.00,'2016-10-09','ACTIVE',7);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (14,'E7891','Marlon','Bautista','Software Engineer',109050.00,'2019-12-03','ON_LEAVE',7);
INSERT INTO `employee` (`id`, `emp_code`, `first_name`, `last_name`, `job_title`, `salary`, `hire_date`, `status`, `department_id`) VALUES (15,'E9385','Olivia','Dela Cruz','QA Analyst',56550.00,'2025-09-03','INACTIVE',7);

-- 3. Salary ledger (child of employee). HIRE rows open each balance;
--    the remaining rows are raises and bonuses already included in salary.

INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (1,1,107500.00,'HIRE','2022-05-20 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (2,2,126050.00,'HIRE','2026-08-03 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (3,3,47400.00,'HIRE','2020-12-27 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (4,4,53250.00,'HIRE','2026-09-04 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (5,5,43650.00,'HIRE','2025-12-28 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (6,6,32800.00,'HIRE','2019-02-26 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (7,7,57150.00,'HIRE','2016-06-12 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (8,8,129350.00,'HIRE','2017-01-13 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (9,9,148650.00,'HIRE','2024-08-15 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (10,10,47350.00,'HIRE','2020-12-31 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (11,11,59750.00,'HIRE','2019-01-24 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (12,12,38000.00,'HIRE','2019-03-29 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (13,13,54500.00,'HIRE','2016-10-09 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (14,14,109050.00,'HIRE','2019-12-03 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (15,15,56550.00,'HIRE','2025-09-03 09:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (16,9,5000.00,'RAISE','2026-11-15 10:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (17,8,5000.00,'RAISE','2026-11-15 10:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (18,2,5000.00,'RAISE','2026-11-15 10:00:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (19,6,2500.00,'BONUS','2026-11-20 09:30:00.000000');
INSERT INTO `salary_changes` (`id`, `employee_id`, `amount_change`, `reason`, `changed_at`) VALUES (20,12,2500.00,'BONUS','2026-11-20 09:30:00.000000');
