-- INFOMAN1 Week 16 - additive migration: composite ledger index
-- ---------------------------------------------------------------------------
-- Owner    : this file (INFOMAN1 Week 16). It is NOT owned by Hibernate:
--            application.properties sets spring.jpa.hibernate.ddl-auto=none, so
--            the application never changes the schema.
-- Base     : docs/week13/schema.sql in the WEBDEV2 repository creates
--            salary_changes with only KEY idx_salary_changes_employee
--            (employee_id). That file stays the source of truth for the base
--            schema; this migration is a separate, reviewed step on top of it.
-- Applied  : by verification.ps1 as the administrator, against the disposable
--            database webdev2_week16_test. A real deployment would run it as a
--            DBA/CI migration after a backup and before the new build starts.
-- Change   : add (employee_id, changed_at). Additive only: no column, row or
--            query result changes. It is safe to deploy before the code that
--            benefits from it.
-- Rollback : DROP INDEX idx_salary_changes_employee_changed ON salary_changes;
--
-- Trade-off, measured in evidence/06..08:
--   before -> an employee-history query filters on employee_id with the
--             single-column key and then sorts in a filesort;
--   after  -> the composite key returns the rows already ordered by
--             changed_at, so the sort disappears and a LIMIT can stop early.
--   cost   -> every INSERT into salary_changes maintains one more secondary
--             index (a little write work and disk). The ledger is append-only
--             and read by history/report views, so the read win is the right
--             trade here.
--
-- ALGORITHM=INPLACE, LOCK=NONE keeps the table readable and writable while the
-- index is built. InnoDB supports this for adding a secondary index. On a very
-- old server, remove those two options and schedule a maintenance window.
-- ---------------------------------------------------------------------------

ALTER TABLE salary_changes
  ADD INDEX idx_salary_changes_employee_changed (employee_id, changed_at),
  ALGORITHM=INPLACE, LOCK=NONE;
