# M03-W1 production round 13

- Candidate key: `AUX-027.restart` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_google_drive_auto_restart_test.dart`.
- Selector: on a file-backed Host fixture, invoke the Google Drive worker's auto artifact path against a mocked Drive API, then close and reopen the SQLite store and assert the persisted Drive settings and last-success checkpoint match their pre-close values. The mock records the three uploaded artifacts and confirms no new upload occurred during reopen.
- Scope/limitation: this covers the auto artifact path and durable settings/checkpoint across a fresh store instance, but does not enter the wall-clock due gate in `runDueBackup()` or re-run scheduling after reopen. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
