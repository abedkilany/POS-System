# M03-W1 production round 11

- Candidate key: `AUX-027.concurrency` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_google_drive_due_concurrency_test.dart`.
- Selector: pause a real backup upload behind a mocked Google Drive HTTP boundary, invoke `GoogleDriveBackupService.runDueBackup()` on the same Host store while the first operation is active, and assert that the due check causes no additional request or upload. Release the held upload and verify its success checkpoint.
- Scope/limitation: this covers the automatic due-check's active-run guard while an upload is in progress. It does not exercise two overlapping uploads or automatic scheduling on a date after the due threshold. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
