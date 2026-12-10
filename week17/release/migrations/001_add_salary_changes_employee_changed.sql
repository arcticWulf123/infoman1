-- Week 17 release — migration 001, revision wk17-1
-- ---------------------------------------------------------------------------
-- Adds the composite index used by the "employee history, newest first" query:
--
--   SELECT ... FROM salary_changes
--    WHERE employee_id = ?
--    ORDER BY changed_at DESC
--    LIMIT 20;
--
-- Week 16 measured 20,001 ledger rows for one employee:
--   before: idx_salary_changes_employee + Using filesort (~40.7 ms)
--   after:  idx_salary_changes_employee_changed + Backward index scan (~5.4 ms)
--
-- WHY THIS ORDER
--   The leftmost column must match the equality filter (employee_id); the
--   second column supplies the requested order (changed_at). The reverse order
--   would not help this query.
--
-- SAFETY
--   This file is a no-op if the index already exists, so the same migration can
--   be applied to a Week 16 database or to a fresh install. It only adds an
--   index: no row, column or result changes. INPLACE / LOCK=NONE lets InnoDB
--   build the secondary index while the table stays readable and writable
--   (MySQL 5.6+; older servers can omit those clauses and take the copy path).
--
-- ROLLBACK
--   DROP INDEX idx_salary_changes_employee_changed ON salary_changes;
--
-- WHO RUNS IT
--   The maintainer / schema owner, never the runtime account.
-- ---------------------------------------------------------------------------

SET NAMES utf8mb4;

SET @index_exists := (
  SELECT COUNT(*)
    FROM information_schema.STATISTICS
   WHERE TABLE_SCHEMA = DATABASE()
     AND TABLE_NAME   = 'salary_changes'
     AND INDEX_NAME   = 'idx_salary_changes_employee_changed'
);

SET @ddl := IF(
  @index_exists = 0,
  'ALTER TABLE salary_changes
     ADD INDEX idx_salary_changes_employee_changed (employee_id, changed_at),
     ALGORITHM=INPLACE, LOCK=NONE',
  'SELECT ''migration 001: idx_salary_changes_employee_changed already present'' AS migration_note'
);

PREPARE migration_stmt FROM @ddl;
EXECUTE migration_stmt;
DEALLOCATE PREPARE migration_stmt;
