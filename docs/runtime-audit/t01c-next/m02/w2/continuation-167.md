# M02-W2 continuation 167

**Prior head:** `9ac76a9e7cedebececb67a79a98a3586755e734b`.

**Execution:** strengthened and statically reviewed the existing unrun `INV-003.retry_idempotency` candidate. No test, analyzer, build, app, runtime, or Actions execution. Requirement remains PARTIAL / NOT_RUN; no acceptance is claimed.

## INV-003 same-method replay durable postimage

The existing case `default costing uses Unified Batch and repeated selection is stable` in `test/runtime_audit_stock_settings_test.dart` calls the public domain setter twice with `InventoryCostingMethod.batch`. The source returns early when the requested method equals the active method and costing history is nonempty (`lib/data/app_store_pricing_costing_policy.dart:486-503`). The candidate already compared in-memory and direct SQLite `costing_method_history` cardinality. It now also reads `settings.inventory_costing_method_v1` before and after the repeated call, checks the value is the independently expected `InventoryCostingMethod.batch.code`, compares its durable `updated_at` preimage, and checks the compatibility `local_key_values` mirror still contains the same Batch code. This traces both authoritative and mirror scalar state alongside history.

The fixture uses `support.readyPhase5SqliteStore()` (`test/phase5_manufacturing_transfer_test.dart:54-93`), which calls `LocalDatabaseService.useSqliteDatabaseForTesting`. Therefore it bypasses the production-mode guard that rejects non-Batch methods (`lib/data/app_store_pricing_costing_policy.dart:488-493`). The candidate only supports repeated Batch selection in the SQLite test-store path; it does not establish production behavior for another requested method. Keep PARTIAL / NOT_RUN.

The evidence manifest's selector was corrected to the exact test name. No other test case was changed.

## Structural checks

- `git diff --check` passed.
- `evidence.json` parses as JSON.
- No test or runtime execution.
