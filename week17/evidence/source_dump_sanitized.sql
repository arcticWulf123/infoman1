
/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!50503 SET NAMES utf8mb4 */;
/*!40103 SET @OLD_TIME_ZONE=@@TIME_ZONE */;
/*!40103 SET TIME_ZONE='+00:00' */;
/*!40014 SET @OLD_UNIQUE_CHECKS=@@UNIQUE_CHECKS, UNIQUE_CHECKS=0 */;
/*!40014 SET @OLD_FOREIGN_KEY_CHECKS=@@FOREIGN_KEY_CHECKS, FOREIGN_KEY_CHECKS=0 */;
/*!40101 SET @OLD_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_AUTO_VALUE_ON_ZERO' */;
/*!40111 SET @OLD_SQL_NOTES=@@SQL_NOTES, SQL_NOTES=0 */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `department` (
  `id` bigint NOT NULL AUTO_INCREMENT,
  `name` varchar(255) NOT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_department_name` (`name`)
) ENGINE=InnoDB AUTO_INCREMENT=7 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
/*!40101 SET character_set_client = @saved_cs_client */;

/*!40000 ALTER TABLE `department` DISABLE KEYS */;
INSERT INTO `department` VALUES (1,'Engineering'),(2,'Finance'),(3,'HR'),(4,'IT'),(5,'Marketing'),(6,'Sales');
/*!40000 ALTER TABLE `department` ENABLE KEYS */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `employee` (
  `id` bigint NOT NULL AUTO_INCREMENT,
  `emp_code` char(5) NOT NULL,
  `first_name` varchar(50) NOT NULL,
  `last_name` varchar(50) NOT NULL,
  `job_title` varchar(40) NOT NULL,
  `salary` decimal(10,2) NOT NULL,
  `hire_date` date NOT NULL,
  `status` varchar(20) NOT NULL DEFAULT 'ACTIVE',
  `department_id` bigint NOT NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_employee_emp_code` (`emp_code`),
  KEY `idx_employee_department` (`department_id`),
  CONSTRAINT `fk_employee_department` FOREIGN KEY (`department_id`) REFERENCES `department` (`id`),
  CONSTRAINT `chk_employee_status` CHECK ((`status` in (_utf8mb4'ACTIVE',_utf8mb4'ON_LEAVE',_utf8mb4'INACTIVE')))
) ENGINE=InnoDB AUTO_INCREMENT=15 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
/*!40101 SET character_set_client = @saved_cs_client */;

/*!40000 ALTER TABLE `employee` DISABLE KEYS */;
INSERT INTO `employee` VALUES (1,'E1001','Ada','Lovelace','Programmer',7500.00,'2020-01-15','ACTIVE',1),(2,'E1002','Grace','Hopper','Systems Analyst',6800.00,'2019-03-01','ACTIVE',1),(3,'E1003','Alan','Turing','Researcher',7500.00,'2018-06-20','ON_LEAVE',1),(4,'F2001','Katherine','Johnson','Accountant',5400.00,'2021-02-10','ACTIVE',2),(5,'H3001','Mary','Jackson','Recruiter',4800.00,'2022-05-05','ACTIVE',3),(6,'I4001','Tim','Berners-Lee','Web Developer',6500.00,'2017-09-01','ACTIVE',4),(7,'S6001','Margaret','Hamilton','Account Manager',5900.00,'2020-11-11','ACTIVE',6),(8,'S6002','Barbara','Liskov','Sales Lead',6500.00,'2019-07-07','INACTIVE',6),(9,'W17A','ReleaseUpdated','Candidate','Verifier II',4421.00,'2024-02-29','ACTIVE',1);
/*!40000 ALTER TABLE `employee` ENABLE KEYS */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `salary_changes` (
  `id` bigint NOT NULL AUTO_INCREMENT,
  `employee_id` bigint NOT NULL,
  `amount_change` decimal(10,2) NOT NULL,
  `reason` varchar(20) NOT NULL,
  `changed_at` datetime(6) NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_salary_changes_employee` (`employee_id`),
  KEY `idx_salary_changes_employee_changed` (`employee_id`,`changed_at`),
  CONSTRAINT `fk_salary_changes_employee` FOREIGN KEY (`employee_id`) REFERENCES `employee` (`id`),
  CONSTRAINT `chk_salary_changes_reason` CHECK ((`reason` in (_utf8mb4'HIRE',_utf8mb4'RAISE',_utf8mb4'BONUS',_utf8mb4'DEDUCTION',_utf8mb4'ADJUSTMENT')))
) ENGINE=InnoDB AUTO_INCREMENT=17 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
/*!40101 SET character_set_client = @saved_cs_client */;

/*!40000 ALTER TABLE `salary_changes` DISABLE KEYS */;
INSERT INTO `salary_changes` VALUES (1,1,7000.00,'HIRE','2020-01-15 09:00:00.000000'),(2,2,6800.00,'HIRE','2019-03-01 09:00:00.000000'),(3,3,7200.00,'HIRE','2018-06-20 09:00:00.000000'),(4,4,5400.00,'HIRE','2021-02-10 09:00:00.000000'),(5,5,4800.00,'HIRE','2022-05-05 09:00:00.000000'),(6,6,6100.00,'HIRE','2017-09-01 09:00:00.000000'),(7,7,5900.00,'HIRE','2020-11-11 09:00:00.000000'),(8,8,6500.00,'HIRE','2019-07-07 09:00:00.000000'),(9,1,500.00,'RAISE','2021-01-15 09:00:00.000000'),(10,3,300.00,'BONUS','2019-06-20 09:00:00.000000'),(11,6,400.00,'RAISE','2018-09-01 09:00:00.000000'),(12,9,4321.00,'HIRE','2026-12-09 12:35:37.032794'),(13,9,100.00,'RAISE','2026-12-09 12:35:37.674457');
/*!40000 ALTER TABLE `salary_changes` ENABLE KEYS */;
/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!50503 SET character_set_client = utf8mb4 */;
CREATE TABLE `auth_user` (
  `id` bigint NOT NULL AUTO_INCREMENT,
  `username` varchar(50) NOT NULL,
  `password_hash` varchar(68) NOT NULL,
  `role` varchar(20) NOT NULL,
  `enabled` tinyint(1) NOT NULL DEFAULT '1',
  `created_at` datetime(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_auth_user_username` (`username`),
  CONSTRAINT `chk_auth_user_role` CHECK ((`role` in (_utf8mb4'READER',_utf8mb4'MANAGER')))
) ENGINE=InnoDB AUTO_INCREMENT=3 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
/*!40101 SET character_set_client = @saved_cs_client */;

/*!40000 ALTER TABLE `auth_user` DISABLE KEYS */;
-- auth_user INSERT redacted from the committed evidence.\r\n-- The rehearsal restored the real BCrypt rows; local provisioning recreates them.\r\n-- No password or password hash is stored in the repository.
/*!40000 ALTER TABLE `auth_user` ENABLE KEYS */;
/*!40103 SET TIME_ZONE=@OLD_TIME_ZONE */;

/*!40101 SET SQL_MODE=@OLD_SQL_MODE */;
/*!40014 SET FOREIGN_KEY_CHECKS=@OLD_FOREIGN_KEY_CHECKS */;
/*!40014 SET UNIQUE_CHECKS=@OLD_UNIQUE_CHECKS */;
/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
/*!40111 SET SQL_NOTES=@OLD_SQL_NOTES */;


