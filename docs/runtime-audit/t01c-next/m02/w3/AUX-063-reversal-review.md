# AUX-063.reversal source review

Reviewed the M02 row statically. No tests or runtime actions were performed; execution remains `NOT_RUN`.

`UnifiedBatchPhase4ClosureService.close()` performs the current-state cutover in one database transaction: it ensures per-product/warehouse batch cutovers, asserts unified state, locks runtime costing to batch, and writes the permanent closure timestamp, `completed` state, cleared error, and `read_only` legacy-layer mode. Production startup calls this close operation only; the recovery-reset entry also calls close again. `markBlocked()` only records `blocked` and an error string. No inverse or compensation API removes/reverses the cutover balances, restores prior costing history/settings, or links a compensating operation to the original cutover.

The existing `test/unified_batch_phase4_test.dart:64-115` directly invokes the service against `NativeDatabase.memory()` and checks repeated successful closure. It does not invoke the guarded production startup route and cannot establish a safe reversal contract. A test that simply deletes cutover rows or resets costing would invent semantics and could erase post-cutover inventory/history. Keep `AUX-063.reversal` MISSING / NOT_RUN until an owner-approved compensation/recovery contract defines the expected state and attributable history.

References: `lib/core/services/unified_batch_phase4_closure_service.dart:46-155,157-172,379-440`; `lib/data/app_store_startup_migrations.dart:73-104`; `lib/data/app_store_recovery_reset.dart:404-420`.
