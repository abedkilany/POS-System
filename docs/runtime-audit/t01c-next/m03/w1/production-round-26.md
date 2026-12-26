# M03-W1 production round 26

- Candidate key: `AUX-026.cross_module` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Existing behavioral declaration: `test/runtime_audit_t01c_m03_w1_local_auto_backup_physical_test.dart:14`.
- Selector: the app's after-login backup worker delegates to `LocalAutoBackupService.runDueBackup(_store)` (`lib/app_split_01.dart:149`); the existing behavioral witness drives the same worker's `reason: 'auto'` path and independently decodes the local archive written to disk, checking its manifest and encrypted backup payload.
- Scope/limitation: this traces the app-to-backup-service/filesystem boundary through the exact auto worker path but does not boot the after-login app wrapper or pass through its wall-clock due gate. Existing declaration retained; no duplicate test was added. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
