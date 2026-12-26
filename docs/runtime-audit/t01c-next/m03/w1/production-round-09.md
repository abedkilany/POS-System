# M03-W1 production round 09

- Candidate key: `AUX-025.concurrency` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_auto_direct_sync_concurrency_test.dart`.
- Selector: hold the first configured Direct Client ICE bootstrap request, call `UnifiedAutoDirectSyncController.start()` a second time while the first automatic tick is in flight, and assert only one `/api/sync/ice-config` request is opened before releasing the injected HTTP 500 response.
- Scope/limitation: this isolates overlapping start/tick and realtime bootstrap behavior at the controller/client-session boundary. Since the injected bootstrap failure prevents peer connection, it does not cover concurrent pushes/pulls after a session is established. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
