# M03-W1 production round 18

- Candidate key: `AUX-026.concurrency` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Existing behavioral declaration: `test/runtime_audit_t01c_m03_w1_local_auto_backup_concurrency_test.dart:11`.
- Selector: begin a local backup with `reason: 'auto'`, immediately start a second auto backup against the same service, expect the second call to fail with `StateError`, then assert the first artifact exists and its output directory contains one artifact.
- Scope/limitation: this exercises the auto worker's active-run exclusion and one-writer output invariant, but calls `createBackupNow()` directly and does not cover concurrent app-start due checks through `runDueBackup()`. Existing declaration retained; no duplicate test was added. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
