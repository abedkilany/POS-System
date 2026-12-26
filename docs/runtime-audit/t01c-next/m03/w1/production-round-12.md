# M03-W1 production round 12

- Candidate key: `AUX-027.cross_module` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_google_drive_auto_artifacts_test.dart`.
- Selector: invoke the Google Drive backup worker's `reason: 'auto'` path with a mocked Drive API, verify it creates the Daily, Weekly, and Monthly receiving folders, and assert the uploaded multipart artifact names and persisted success marker.
- Scope/limitation: this exercises the automatic backup payload and external Drive destination handoff, but calls the worker's auto artifact path directly rather than reaching it through the wall-clock due gate in `runDueBackup()`. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
