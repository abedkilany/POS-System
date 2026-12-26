# AUX-063 failure-atomicity scoped witness review

- Requirement: `AUX-063.failure_atomicity`
- Current disposition: `PARTIAL / UNRESOLVED`, `NOT_RUN`
- Existing owner branch: `audit/t01c/next/m02/w1`
- Runtime, test, analyzer, build, app, and Actions execution: none

## Witness improvement

Extended the existing W1-owned `test/runtime_audit_t01c_m02_w1_phase4_late_invalid_pair_rollback_test.dart` candidate (`AUD-T01C-M02-W1-AUX-063-I-02`) to inspect additional durable side effects around a later-pair failure. The fixture inserts a valid first warehouse/product pair followed in the service's ordered read by a disallowed negative balance. Source order is `lib/core/services/unified_batch_phase4_closure_service.dart:82-145`: the first pair enters `ensureUnifiedCutoverInTransaction` before the later pair throws; `close` wraps those writes in `_db.transaction` at lines 146-150.

The candidate now snapshots and compares direct SQLite reads of:

- source warehouse quantities;
- cutover, inventory batch, and batch-balance rows;
- costing history and the costing-method setting;
- pending sync and sync-event counts;
- closure timestamp/state/error and legacy-layer mode metadata.

This supplements the prior source, cutover, created-batch, and closure-marker checks. It is isolated to the in-memory SQLite fixture and exercises the actual `UnifiedBatchPhase4ClosureService.close` implementation. The assertions remain proposed, not executed.

## Caller limitation and dependency

This is not evidence for the full indexed startup caller. `AppStore.initialize` invokes the service only under `!kIsWeb && LocalDatabaseService.isSqliteAuthoritative && !LocalDatabaseService.isSqliteDatabaseForTesting` at `lib/data/app_store_startup_migrations.dart:73-78`, then persists the costing setting and blocked-state behavior at lines 89-100. The supported test fixture helper `LocalDatabaseService.useSqliteDatabaseForTesting` sets `isSqliteDatabaseForTesting=true` in `lib/core/services/local_database_service_impl_01.dart:56-64`; therefore the disposable fixture cannot reach this startup caller through the current test seam. A supported isolated non-test SQLite startup harness or later owner-authorized seam is needed to exercise the complete route safely.

## Disposition

Retain `PARTIAL / UNRESOLVED / NOT_RUN`. The service-level durable rollback candidate is stronger, but startup gating, caller costing-setting write, startup blocked marker, and prevention of subsequent stock mutation remain unobserved. No eligible central acceptance proposal is made from a direct service call alone. The exact indexed source, direct test path, and remaining caller dependency are recorded for independent manager/architect review.
