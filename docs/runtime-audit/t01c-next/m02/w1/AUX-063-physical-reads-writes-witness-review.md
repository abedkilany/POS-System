# AUX-063 physical-reads/writes witness review

- Requirement: `AUX-063.physical_reads_writes`
- Central status/category at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`: `PARTIAL / UNRESOLVED`
- Candidate status: `NOT_RUN`
- Owner lane: `M02-W1`

## Concrete witness improvement

Expanded the existing `phase 4 closes non-expiry inventory into Unified Batch idempotently` candidate in `test/unified_batch_phase4_test.dart:64-199`. The test still invokes the exact owning write service `UnifiedBatchPhase4ClosureService.close` twice on an isolated native SQLite fixture. Added independent SQL reads that assert:

- the source `warehouse_inventory` row remains exactly `(store-1, main, phase4-plain, 7)`;
- exactly one `unified_batch_cutovers` row exists with the expected store/warehouse/product, first `cutover_at`, opening quantity `7`, and opening unit cost `2.5`;
- the cutover's `opening_batch_id` links to exactly one durable `inventory_batches` header and one `inventory_batch_balances` row, with initial/current quantity `7` and reserved quantity `0`;
- the service's existing assertions still verify costing setting `batch`, one open costing-history row, stable closure metadata across replay, and unchanged `pending_sync_changes` / `sync_events` counts.

Expected values are independently derived from the fixture: one non-expiry product, one source warehouse balance of seven, and its seeded unit cost of 2.5. Schema columns were checked in `lib/core/storage/sqlite/ventio_drift_database_methods_03.dart:35-145`. The service's read/cutover/costing writes are in `lib/core/services/unified_batch_phase4_closure_service.dart:46-155,161-173`.

## Exact witness pin

- Test revision: `d4da2f374008ecc620cbde4d072dca2f5e36a550`
- Test path: `test/unified_batch_phase4_test.dart`
- Selector: `phase 4 closes non-expiry inventory into Unified Batch idempotently`
- Full-file SHA-256: `acacdb690c26784cc1f77e09a369e3b0f7ada700947115982934e795aa0465c8`
- Lines: `64-199`
- Execution: `NOT_RUN`

## Scope limitation and disposition

The indexed description is the native startup cutover. `AppStore.initialize` calls the service only when `!kIsWeb && LocalDatabaseService.isSqliteAuthoritative && !LocalDatabaseService.isSqliteDatabaseForTesting` at `lib/data/app_store_startup_migrations.dart:73-78`; after service success, the caller writes the costing-method scalar at lines 89-93 and handles a closure error/blocked state at lines 94-100. This isolated service test proves independent physical read/write behavior for the service component, but it does not exercise the guarded caller or its second scalar write. The supported test fixture marks its SQLite database as testing, so it cannot reach that startup branch.

**Disposition:** retain `PARTIAL / UNRESOLVED / NOT_RUN`; no central acceptance proposal is submitted from this component-only witness. A supported disposable non-test SQLite startup harness is needed before the indexed caller boundary can be certified. The test change is limited to the existing service-level physical witness and does not claim native startup coverage.
