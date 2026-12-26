# M03-W1 production round 10

- Candidate key: `AUX-025.restart` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_auto_direct_sync_restart_test.dart`.
- Selector: seed a Direct Client product and its serialized sync queue in a file-backed fixture, inject HTTP 500 at the automatic Direct client's ICE bootstrap, close the controller and store, reopen the same SQLite file in a fresh fixture, then compare the product collection and serialized queue with their pre-attempt values.
- Scope/limitation: the failure occurs before peer connection and does not exercise remote commit/recovery or a successful Direct sync across restart. The assertion is limited to local durable preimage surviving a fresh store reopen after the automatic attempt. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
