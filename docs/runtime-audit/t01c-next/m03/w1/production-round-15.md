# M03-W1 production round 15

- Candidate key: `AUX-026.physical_reads_writes` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Existing behavioral declaration: `test/runtime_audit_t01c_m03_w1_local_auto_backup_physical_test.dart:14`.
- Selector: create a real Host store product, invoke `LocalAutoBackupService.createBackupNow(..., reason: 'auto')`, independently read the resulting file, decode its ZIP, and assert the encrypted backup and manifest contents. The automatic due wrapper delegates to this same `reason: 'auto'` worker path at `lib/core/services/local_auto_backup_service_io.dart:137`.
- Scope/limitation: this is a physical local artifact witness for the auto worker path, but it directly invokes the worker and does not cover the wall-clock scheduling gate in `runDueBackup()`. Existing declaration retained; no duplicate test was added. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
