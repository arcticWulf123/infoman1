# Week 18 release-readiness audit

This is the administrative readiness audit, separate from the final-exam
technical evidence.

## Manifest and source locations

| Required item | Submitted location | Status |
| --- | --- | --- |
| Submission metadata and video index | `week18/submission.md` | Present |
| Design, normalization, ACID, privileges, diagnosis | `week18/lecture.md` | Present |
| Complete schema, seed, view, grants, migration, setup example | `week18/release/` | Present |
| Installation, smoke test, restore steps | `week18/setup.md` | Present |
| Final tests and run evidence | `week18/test_matrix.md`, `week18/evidence/` | Present |
| Requirement/evidence mapping | `week18/checkpoint.md` | Present |
| Shared working application | `https://github.com/arcticWulf123/webdev2`, branch `finals` | Cross-referenced |

The database release contains `schema.sql`, `seed.sql`, `views.sql`, sanitized
privilege templates, the additive migration, and `execution_order.md`. It has
no passwords, production data, or private account details.

## Repository-access check

Submission repository: <https://github.com/arcticWulf123/infoman1>, branch
`main`, folder `week18/`. The final application is intentionally not duplicated:
its repository, branch, and role are recorded in `submission.md`. Verify before
submission while signed out that both URLs open and that the Week 18 folder is
visible.

## Video playback and timestamp checklist

Video: <https://youtu.be/RViBOFYopMA> (unlisted, 17:36). A signed-out playback
and audible-narration check was recorded as complete for release handoff.

| Coverage | Timestamp |
| --- | --- |
| Application identity, CRUD, persistence, validation/delete behavior, workflow | 00:00–11:00 (Part A; detailed application index is in the shared application submission) |
| Database overview | 11:00 |
| ERD, keys, constraints, normalization | 11:30 |
| View/report interpretation | 12:30 |
| Savepoint partial/full rollback | 13:30 |
| Restricted accounts and denied operations | 14:45 |
| Backup/restore target verification | 16:00 |
| Handoff and limitations | 17:00 |

Before Moodle submission, replay the unlisted link in a signed-out browser and
confirm the chapters, screen text, and narration remain readable/audible.

## Ownership and known limitations

The assessed student owns the database release, evidence, walkthrough
explanation, and the documented restore-account fix. Authorized contributors,
if any, must be named in `submission.md` before final submission.

Known limitations are listed in `submission.md` and `lecture.md`: one local
MySQL instance; no replication, scheduled backups, retention policy, or
off-site copy; append-only behavior is grant-based; and the report view is not
exposed over HTTP.
