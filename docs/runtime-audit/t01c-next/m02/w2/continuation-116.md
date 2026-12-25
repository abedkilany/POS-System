# M02-W2 continuation 116

**Prior head:** `4dc4faf4a4d7f8e0f9c9fb8f10cb9a5df525fb10`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/fixture reachability review and structural checks only. No test, analyzer, build, application, or runtime execution. `INV-003.invalid_boundary` remains PARTIAL / NOT_RUN.

## INV-003 invalid method reachability

The public inventory domain setter takes `InventoryCostingMethod`, a closed enum (`lib/data/app_store_domains_inventory.dart:58-63`). Its explicit production restriction rejects a non-Batch enum only when neither in-memory nor SQLite testing mode is active (`lib/data/app_store_pricing_costing_policy.dart:486-503`). The costing-method test fixture calls `readyPhase5SqliteStore`, whose helper uses `LocalDatabaseService.useSqliteDatabaseForTesting`, so this path does not exercise the production guard (`lib/core/services/local_database_service_impl_01.dart:31-36`; `test/phase5_manufacturing_transfer_test.dart:54-93`). The persisted setting also stores the enum code after a successful transition, but no public setter accepts malformed text.

No current worker-owned seam reaches the production-mode guard without application/runtime initialization. Do not claim invalid behavior is covered by the SQLite fixture; keep the row PARTIAL until the guard is deterministically reachable or an invalid persisted-input contract is identified.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully; no behavioral claim was added.
