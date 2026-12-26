# M03-W2 production round 17

The current architect ledger lists `SYS-012.concurrency` as M03-W2 / `MISSING`, with no accepted witness, worker claim, or existing candidate. This batch covers concurrent deletion of distinct rows from the same selected JSON-list key; it does not repeat whole-key deletion or Add Record concurrency.

Candidate declaration: `test/runtime_audit_t01c_m03_w2_database_selected_rows_concurrency_test.dart` — `M03 concurrent selected-row deletes preserve both requested removals`. Two `DatabasePage` instances load the same three-row key. One selects the first row and the other selects the second; both confirmation dialogs are opened before either delete completes. The test invokes both confirmations and independently queries `local_key_values`, asserting only the unselected row remains.

This is a scoped candidate for overlapping selected-row mutations. Execution remains `NOT_RUN`; no runtime outcome is claimed.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; runtime introspection is unavailable in this session.

No application code changed. No test, analyzer, build, app, or action was run.
