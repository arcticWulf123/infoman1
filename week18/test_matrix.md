# Week 18 final test matrix

All database-release checks below were executed on 2026-12-11 against the
frozen `wk17-1` release. Application CRUD evidence is the shared WEBDEV2 final
application on branch `finals`, demonstrated in the linked unlisted video.

| ID | Test and expected result | Actual result | Evidence |
| --- | --- | --- | --- |
| R1 | Clean schema/seed: 6 departments, 8 employees, 11 ledger rows, payroll 50900.00 | Pass | `evidence/release-counts.txt` |
| R2 | Joined `v_employee_salary`: 8 rows, salary and ledger total 50900.00, drift 0.00 | Pass | `evidence/release-counts.txt`, `evidence/report-transcript.txt` |
| R3 | Department aggregate reflects joined base data; empty Marketing is absent by inner join | Pass: Engineering 21800, Finance 5400, HR 4800, IT 6500, Sales 12400 | `evidence/report-transcript.txt` |
| R4 | Savepoint rollback removes only the later pair of writes | Pass: 8000/4 rows becomes 7700/3 rows | `evidence/savepoint-transcript.txt` |
| R5 | Full rollback removes all transaction writes | Pass: baseline returns to 7500/2 rows and zero drift | `evidence/savepoint-transcript.txt` |
| R6 | Runtime account may use application tables but cannot rewrite append-only ledger | Pass: `ERROR 1142` on `UPDATE salary_changes` | `evidence/privilege-denials.txt` |
| R7 | Runtime account cannot perform schema DDL | Pass: `ERROR 1142` on `CREATE TABLE` | `evidence/privilege-denials.txt` |
| R8 | Report account can read only the view, not a base table | Pass: `ERROR 1142` on `SELECT employee` | `evidence/privilege-denials.txt` |
| R9 | Restore target has identical rows and zero-drift view | Pass: 6/8/11/50900.00 and 8 report rows | `evidence/restore-verification.txt` |
| R10 | Restore identities remain restricted | Pass: target ledger update and target base-table report read both return `ERROR 1142` | `evidence/restore-verification.txt` |
| A1 | CRUD for both principal resources persists after reload | Demonstrated in video Part A | video, application final branch |
| A2 | Invalid/duplicate input and related-record deletion are rejected | Demonstrated in video Part A; DB constraint behavior is documented | video; `week17/verification.sql` and `week17/uat.md` |
| A3 | Application salary workflow writes employee and ledger atomically; forced post-write failure leaves no partial data | Demonstrated in video Part A | video; `week17/verification.sql`, `week17/uat_rollback_trigger.sql` |

The earlier UAT includes duplicate key, invalid foreign key, `CHECK`, delete
policy, successful transaction, and forced rollback cases. It is retained as
the source-level test detail in `../week17/uat.md`, `../week17/verification.sql`,
and `../week17/evidence/`. No production or personal data was used.

## Fixed defect verified by the final run

The first restore rehearsal reused source runtime/report account names. Because
the grant template starts with `REVOKE ALL`, configuring the target removed the
source grants. The final release uses one account pair per database; R9 and R10
verify the repaired target without weakening the source account boundaries.
