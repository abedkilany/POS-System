# M03-W1 production round 08

- Candidate key: `AUX-025.failure_atomicity` (current ledger: MISSING, `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_auto_direct_sync_failure_atomicity_test.dart`.
- Selector: invoke `UnifiedAutoDirectSyncController.start()` for an isolated Direct Client after adding a local product, and make the configured signaling endpoint return HTTP 500 for `/api/sync/ice-config`. Assert that automatic Direct sync attempts that endpoint and that the product state and serialized SQLite sync queue remain equal to their pre-attempt values.
- Scope/limitation: this injects failure during Direct client session bootstrap, before peer connection and remote sync commit. It witnesses local preimage preservation for this failure stage; it does not certify rollback after a remote push/pull has begun or behavior at other commit stages. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
