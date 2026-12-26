# M02-W2 continuation 168

**Prior head:** `87d3b6aa1c986bd8eca7eb05a6f94d1da2ed89b3`.

**Execution:** recorded the final test locator for the strengthened `INV-003.retry_idempotency` candidate. No test, analyzer, build, app, runtime, or Actions execution. Status remains PARTIAL / NOT_RUN.

## Evidence locator

- Requirement: `INV-003.retry_idempotency` (M02-W2)
- Test revision: `87d3b6aa1c986bd8eca7eb05a6f94d1da2ed89b3`
- Path: `test/runtime_audit_stock_settings_test.dart`
- Selector: `default costing uses Unified Batch and repeated selection is stable`
- Lines: 63-109
- Full-file SHA-256: `61153d6873f7eff4571853007d9a3b090c8e365307c9152f8797d221d4119fae`
- Fixture: isolated phase-5 SQLite test AppStore; setter called with Batch twice.
- Independent expected values: `InventoryCostingMethod.batch.code`, unchanged method history cardinality, unchanged durable setting value and `updated_at`, and matching compatibility mirror.
- Remaining scope: production-mode alternative-method rejection is not exercised by the SQLite test-store fixture. Candidate remains NOT_RUN.
