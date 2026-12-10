-- Week 17 UAT fixture — NOT part of the release schema.
-- ---------------------------------------------------------------------------
-- The release uses a real transaction for the happy path, but a deliberate
-- post-write failure needs a deterministic database rejection. This trigger
-- fires on the ledger insert for one marker amount, after the employee insert
-- has already run, and reports how many employee rows it can see inside the
-- open transaction. It is applied only to the disposable UAT target and is
-- dropped after the scenario.
--
-- Do not install this in a production database.
-- ---------------------------------------------------------------------------

DROP TRIGGER IF EXISTS trg_week17_uat_fail_hire;

DELIMITER $$
CREATE TRIGGER trg_week17_uat_fail_hire
BEFORE INSERT ON salary_changes
FOR EACH ROW
BEGIN
  DECLARE visible_rows INT;
  DECLARE failure_message VARCHAR(255);

  IF NEW.amount_change = 999999.99 THEN
    SELECT COUNT(*) INTO visible_rows
      FROM employee
     WHERE salary = 999999.99;

    SET failure_message = CONCAT(
      'week17 UAT forced failure after employee insert; employee_rows=',
      visible_rows);

    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = failure_message;
  END IF;
END$$
DELIMITER ;
