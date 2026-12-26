# M03-W1 production round 27

- Candidate key: `AUX-026.normal` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Existing behavioral declaration: `test/runtime_audit_t01c_m03_w1_local_auto_backup_physical_test.dart:14`.
- Selector: the existing test runs `LocalAutoBackupService.createBackupNow(..., reason: 'auto')` on a Host store and verifies a real archive with the automatic manifest, encrypted backup payload, and expected cipher is written and readable.
- Scope/limitation: this establishes the normal auto-worker artifact path but bypasses the parent `runDueBackup()` date/duplicate guards. The due wrapper calls the same worker only after a fixed `DateTime.now()` threshold and has no injectable clock seam, so the scheduled trigger is not deterministically exercised. Existing declaration retained; no duplicate test was added. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
