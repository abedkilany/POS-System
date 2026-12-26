# M03-W1 production round 17

- Candidate key: `AUX-026.restart` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Existing behavioral declaration: `test/runtime_audit_t01c_m03_w1_local_auto_backup_restart_test.dart:11`.
- Selector: on a file-backed store, configure local backup, create a real archive with `reason: 'auto'`, close and reopen the SQLite store, then verify settings, last-success timestamp, artifact existence, and artifact bytes survive the fresh service instance.
- Scope/limitation: this witnesses local auto artifact and durable-state survival across reopen, but invokes the worker directly rather than the wall-clock `runDueBackup()` wrapper. Existing declaration retained; no duplicate test was added. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
