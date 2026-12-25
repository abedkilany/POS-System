# M02-W2 continuation 109

**Prior head:** `3648d5553c20b5815ee9257aae27ff11f8d9d34c`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test-fixture review and structural checks only. No test, analyzer, build, application, or runtime execution. `SET-015.restart` remains PARTIAL / NOT_RUN.

## SET-015 same-instance reload versus restart

The W15 negative-cash candidate invokes `store.runtime.reloadAllAfterDatabaseChange()` and then checks the policy, but it retains the same AppStore/database instance (`test/runtime_audit_w15_device_policy_test.dart:226-240`). That method reloads `_storeProfile` and reconfigures the AccountingService policy on the existing store (`lib/data/app_store_startup_migrations_deferred_loading.dart:495-499`), so it is not a fresh-instance restart.

The shared Phase5 helper's shutdown/reset path followed by `readyPhase5SqliteStore` calls `initializeFreshSqlite`, which starts a clean database rather than reopening the just-written file (`test/phase5_manufacturing_transfer_test.dart:30-60`). The current test therefore provides same-instance reload evidence, not profile survival across database/AppStore reopen. Keep PARTIAL pending a fixture that reopens the same persisted SQLite database.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
