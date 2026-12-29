# R16 owner decisions — 2026-12-29

Owner authorized the two proposed dispositions and requested execution without further routine questions.

- SYS-003.normal: retain the existing backup merge domain and do not introduce a new UI. The explicit selected customer section path merges missing/newer customer rows by ID with durable local/outbox writes; other explicit sections fail closed. The legacy unselected path remains unchanged. This is a bounded source-level witness, not proof of arbitrary inventory/accounting merge or runtime success.
- SYS-043.failure_atomicity: the existing diagnostic trace clear is process-local, not a durable transaction. Owner approved non-applicability of the durable failure-atomicity axis; no artificial persistent trace or database fault path is introduced. Record as NOT_APPLICABLE_OWNER_APPROVED, not as a passing test.
- AUX-072: before retiring the legacy stock column, retain a verified SQLite pre-retirement artifact beside the local database. Recovery requires stopping the app, safeguarding the current database and sidecars, and restoring the verified artifact into an isolated path with a compatible pre-retirement application/schema. Do not overwrite live data or use an old artifact as automatic rollback after subsequent transactions. The artifact contains business data; protect it with the same filesystem permissions as the database. No live recovery drill was run.
- QUO-002: the invoice/quotation link and their outgoing events are one posting transaction; optional settlement remains a separate operation. If settlement fails after posting, recover against the already-linked invoice rather than posting it again.

All new witnesses are NOT_RUN. No UI, CI run, build, analyzer, or main merge was authorized for this batch.
