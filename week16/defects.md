# Week 16 defects — F4

This file records what the database work found. Numbering continues from the
Week 15 INFOMAN1 list; WEBDEV2's Week 16 list is separate (D16, D17, D18) and is
linked at the end.

**Summary:** one cross-layer defect diagnosed (D19, open), one deliberate design
boundary documented (D20), one latent message-quality issue (D21, low), and
three hypotheses measured and dismissed. No data-loss defect was found: every
failed write in the suite left both tables unchanged.

| # | Defect | Severity | Status |
| --- | --- | --- | --- |
| D19 | A database rejection outside the integrity family becomes an opaque HTTP 500 | Medium | Diagnosed; patch proposed |
| D20 | `salary = SUM(ledger)` is enforced by the application, not the schema | Low (by design) | Accepted; view detects drift |
| D21 | The integrity handler labels every `DataIntegrityViolationException` a duplicate | Low | Open; latent |
| — | `EXPLAIN` tree output, empty result sets, `ROW_COUNT()` semantics | — | Not defects |

---

## D19 — correct rollback, unhelpful answer

| Field | Value |
| --- | --- |
| Severity | Medium (support cost, misleading client contract; no data loss) |
| Found by | the INFOMAN1 cross-layer probe (C19), using the Week 16 rollback trigger |
| Layers | HTTP handler ← Spring exception mapping ← JDBC ← MySQL |
| Status | Diagnosed in WEBDEV2 `week16`; not patched in this branch |
| Evidence | `evidence/09-cross-layer-500.txt`, `evidence/01-runtime-cases.txt` |

### Symptom

A manager POSTs a valid employee whose opening `HIRE` amount hits the test
trigger (`999999.99`). The row is rolled back, but the response is:

```http
HTTP/1.1 500
{"status":500,"message":"An unexpected error occurred","errors":null,"timestamp":"..."}
```

The same API, same session, same endpoint, returns a useful `409` for a
duplicate `empCode`:

```http
HTTP/1.1 409
{"status":409,"message":"Duplicate value: a department with that name or an employee with that code already exists",...}
```

The direct SQL session says exactly what happened:

```
ERROR 1644 (45000) at line 6: week16 forced failure after employee insert; employee_rows=1
```

After both requests, the database is unchanged: `0` rows for `TRG01`/`TRG02`,
`8` employees, `11` ledger rows. The transaction boundary is correct. The
**answer** is not.

### Root cause

Exception mapping, not SQL and not the transaction:

```
MySQL SIGNAL SQLSTATE '45000'
  -> JDBC SQLException (class 45, user-defined)
  -> Spring UncategorizedSQLException
       extends DataAccessException
       is NOT a DataIntegrityViolationException
  -> GlobalExceptionHandler has handlers for
       DataIntegrityViolationException -> 409
       ... and a catch-all Exception -> 500
  -> catch-all wins -> generic 500
```

Spring maps the SQLSTATE classes it knows: `23xxx` integrity violations become
`DataIntegrityViolationException` (and `DuplicateKeyException`), deadlocks and
lock timeouts get their own subclasses. A user-defined `45000` is deliberately
"uncategorised", so it falls through to the last handler. The application did
nothing wrong; its error **contract** has a hole for that family.

This is test-trigger-induced, but the same hole is reachable in production by a
deadlock, a lock-wait timeout, or a database that closes a connection mid-write.
Those are also not `DataIntegrityViolationException`.

### Proposed patch (WEBDEV2 `GlobalExceptionHandler`)

Add a handler **after** the integrity handler, so the more specific one still
wins:

```java
@ExceptionHandler(DataAccessException.class)
public ResponseEntity<ErrorResponse> handleDataAccess(DataAccessException ex) {
    String sqlState = ex.getMostSpecificCause() instanceof SQLException sql
            ? sql.getSQLState() : "unknown";
    String correlationId = UUID.randomUUID().toString();

    // Log the detail for support; never return it to the client.
    log.error("Database rejected a change (sqlState={}, ref={})",
              sqlState, correlationId, ex);

    ErrorResponse body = new ErrorResponse(
            HttpStatus.CONFLICT.value(),
            "The database rejected this change; nothing was saved. Reference " + correlationId,
            null);

    return ResponseEntity.status(HttpStatus.CONFLICT).body(body);
}
```

Two refinements worth considering:

- map `DeadlockLoserDataAccessException` / `CannotAcquireLockException` to `503`
  with a `Retry-After` header rather than `409`;
- keep `DataIntegrityViolationException` ahead of it so duplicate/FK/CHECK
  messages do not regress.

### Regression test

Reuse the existing test trigger in the MySQL test profile:

1. POST an employee with `salary = 999999.99` and expect `409` (not `500`);
2. assert the response contains a reference id and **no SQL text, table name or
   constraint name**;
3. assert the employee count is unchanged;
4. keep the duplicate-code case asserting `409` with the duplicate message.

This belongs in `EmployeeApiSecurityTest` or a new `EmployeeApiDatabaseErrorTest`
on the MySQL test profile. It must not replace the existing rollback test: that
one proves the data outcome; this one proves the answer.

### Why this is not a data-loss defect

The rollback is verified on a second connection: neither table has the failed
row, and the magic salary appears nowhere. The view drift stays `0.00`. D19 is
about how the failure is reported, which is still a real user-facing problem but
a different category.

---

## D20 — the salary invariant is enforced by the application, not the schema

| Field | Value |
| --- | --- |
| Severity | Low (deliberate design boundary) |
| Found by | C10b while designing the constraint cases |
| Status | Accepted; documented and detected |
| Evidence | `evidence/01-runtime-cases.txt` (C10b block), `lecture.md` §2 |

### Observation

The schema permits this:

```sql
INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (2, -100.00, 'DEDUCTION', NOW(6));
```

`employee.salary` is still `6800.00`, the ledger now sums to `6700.00`, and the
view reports `drift = 100.00`. MySQL accepted a row that breaks the invariant.

This is not a missing `CHECK`: a negative amount is a valid deduction. The rule
is relational — it compares a parent column with an aggregate of child rows —
and a row-level `CHECK` cannot see other rows. It would need a trigger or a
generated/maintained total, and both add write cost and failure modes.

### Why it is accepted

- The ledger is append-only at the grant level: `webdev2_test` has `SELECT`,
  `INSERT`, `DELETE` on `salary_changes` but **no `UPDATE`**. History cannot be
  silently rewritten.
- Normal writes go through the service, which updates the cached salary and
  appends the ledger row in one transaction.
- The view exposes `drift` on every read, so a broken invariant is visible
  immediately; `F2` asserts drift is 0 after the suite.

### Operational rule

Any direct repair, import or migration that touches `salary_changes` must update
`employee.salary` in the same transaction, then verify:

```sql
SELECT COUNT(*) AS drift_rows FROM v_employee_salary WHERE drift <> 0;
```

If a stronger guarantee is ever required, the honest options are a trigger that
recomputes and compares the sum on each ledger change, or moving the cached
total out of `employee` entirely. Both are design changes, not a one-line fix.
This week documents the boundary instead of pretending it does not exist.

---

## D21 — every integrity violation is reported as a duplicate

| Field | Value |
| --- | --- |
| Severity | Low (message quality; normal API paths validate first) |
| Found by | reading `GlobalExceptionHandler` while diagnosing D19 |
| Status | Open; latent |
| Evidence | code review; the duplicate path is visible in `09-cross-layer-500.txt` |

`handleDataIntegrityViolation` returns the same body for every member of the
family:

```java
"Duplicate value: a department with that name or an employee with that code already exists"
```

That is correct for `ERROR 1062`, but the same handler also catches foreign-key
(`1452`), check-constraint (`3819`) and not-null (`1048`) violations. Those are
not duplicates. In normal use the service validates first, so an API client
rarely reaches this handler for anything except a duplicate code — but a race
(a department deleted between the existence check and the insert) or a future
constraint would produce a misleading message.

**Suggested fix:** inspect the most specific cause / constraint name and choose
a message, or return a generic `409 "The change conflicts with existing data"`
and let the field-level validation carry the detail. Do not leak the raw SQL.

This is separate from D19: D21 is about the wrong message inside the mapped
family; D19 is about a family that is not mapped at all.

---

## Investigated and not changed

| Hypothesis | Measured | Verdict |
| --- | --- | --- |
| MySQL's default `EXPLAIN` is broken because it prints a tree | `EXPLAIN FORMAT=TRADITIONAL` prints the classic `type/key/rows/Extra` table; the tree is the MySQL 9 default | Not a defect; the harness asks for the format it wants to read |
| The report view returns a row of `NULL`s for an empty department | `SELECT ... WHERE department = 'Marketing'` returns **zero rows**, and the UI shows its empty state | Not a defect; zero rows is the correct SQL meaning of "empty" |
| `ROW_COUNT()` can be used after a failed statement to prove nothing was written | After an error it is not a reliable row count; the harness reads it only after **successful** statements and uses a separate `SELECT COUNT(*)` for the proof | Not a defect; a test-design trap avoided |
| `?page=-1`, `?size=0`, `?sort=notacolumn` cause `500` | Spring clamps/normalises the first two and already returns `400` for the unknown sort (WEBDEV2 D16 investigation) | Not defects; measured rather than assumed |
| The FK refusal (`ERROR 1451`) means the "no delete with history" rule is a database rule | The FK refuses the parent while children exist, but the service's rule is stricter: it returns `409` **before** SQL and names the salary history | Not a defect; two layers, one protected invariant. The DB is the floor, not the whole rule |

Lesson repeated from Week 16 of WEBDEV2: confirm a defect with the layer that
actually owns it. A pretty error from the wrong layer is still the wrong error;
a correct refusal with an ugly message is still a correct refusal.

---

## Cross-reference to WEBDEV2

| WEBDEV2 | Title | Status |
| --- | --- | --- |
| D16 | SQL logging in the shipped profile | Fixed (`show-sql=false`, `dev` profile) |
| D17 | Expired session reported as CSRF `403` | Fixed (anonymous CSRF → `401`) |
| D18 | Rotated CSRF token needs a reload | Open, low |
| D19 | This file: opaque `500` for a non-integrity DB rejection | Open, diagnosed here |

WEBDEV2 branch: <https://github.com/arcticWulf123/webdev2/tree/week16>
