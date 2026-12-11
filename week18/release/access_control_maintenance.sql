-- Week 17 release — maintenance identities for backup and restore (sanitized)
-- ---------------------------------------------------------------------------
-- These accounts exist only for the backup/restore rehearsal. They are NOT
-- application identities and are not used by the running application.
--
--   wk17_backup   reads the synthetic source database for mysqldump
--   wk17_restore  creates tables and inserts rows into the empty target
--
-- Placeholders, substituted in a local copy only:
--   <SOURCE_DB>          e.g. infoman1_week17_source
--   <TARGET_DB>          e.g. infoman1_week17_restore
--   <BACKUP_PASSWORD>
--   <RESTORE_PASSWORD>
--
-- WHY THESE GRANTS
--   backup  : SELECT + SHOW VIEW + TRIGGER + LOCK TABLES. No write, no DDL.
--             LOCK TABLES is what mysqldump expects around a consistent read;
--             --single-transaction keeps the data snapshot consistent without
--             blocking writers for the whole dump.
--   restore : CREATE, INSERT, ALTER, INDEX, REFERENCES, SELECT on the target.
--             No DELETE/UPDATE (the target is empty), no DROP (the dump is
--             generated with --skip-add-drop-table), and no access to the
--             source database.
--
-- The application runtime account gets neither set of privileges. Do not grant
-- backup administration to wk17_runtime.
--
-- Run as a maintainer, after both databases exist.
-- ---------------------------------------------------------------------------

SET NAMES utf8mb4;

CREATE USER IF NOT EXISTS 'wk17_backup'@'localhost'
  IDENTIFIED BY '<BACKUP_PASSWORD>';
ALTER USER 'wk17_backup'@'localhost'
  IDENTIFIED BY '<BACKUP_PASSWORD>';
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'wk17_backup'@'localhost';

GRANT SELECT, SHOW VIEW, TRIGGER, LOCK TABLES
  ON <SOURCE_DB>.* TO 'wk17_backup'@'localhost';

CREATE USER IF NOT EXISTS 'wk17_restore'@'localhost'
  IDENTIFIED BY '<RESTORE_PASSWORD>';
ALTER USER 'wk17_restore'@'localhost'
  IDENTIFIED BY '<RESTORE_PASSWORD>';
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'wk17_restore'@'localhost';

GRANT CREATE, INSERT, ALTER, INDEX, REFERENCES, SELECT
  ON <TARGET_DB>.* TO 'wk17_restore'@'localhost';

SHOW GRANTS FOR 'wk17_backup'@'localhost';
SHOW GRANTS FOR 'wk17_restore'@'localhost';
