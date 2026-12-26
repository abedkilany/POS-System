# M02-W2 continuation 178 — PRD-025 CSV sync candidate

**Proposal for manager review:** `PRD-025.sync` → `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`. This is a worker proposal only; central ledger/status unchanged. The witness has not been run.

## Exact witness

- Test path: `test/runtime_audit_t01c_m02_w2_supplier_price_csv_sync_test.dart`
- Test revision: `5f7aff4ad65c6464931db26500fabe92d5113fe0`
- Selector: `AUD-T01C-M02-W2-PRD-025-SY-01 supplier CSV import writes its exact sync payload`
- Candidate lines: `62-223`
- Full-file SHA-256: `bb5ffbfab1828c5a26978bf8a42c73ff4888bd08d81f85b2addb0a044dceb8e1`
- Owner route: the Product editor invokes CSV selection in `lib/features/products/products_page_components_03.dart:369-448`. On Product editor Save, `lib/features/products/products_page_methods_02.dart:571-583` sends the drafted supplier rows to the public AppStore owner; `lib/data/app_store_supplier_insights.dart:212-334` normalizes the row, records its `supplier_product_price` create event and persists dirty state/outbox.
- Fixture and input: phase-5 SQLite AppStore, one existing product, one supplier, and one in-memory CSV file with a single row: cost `2.75`, currency `LBP`, supplier SKU `SKU-CSV-25`, minimum quantity `5`, lead time `7`, notes `steady stock`. The supported `FilePicker.platform` seam records the actual UI request and supplies bytes.
- Independently derived durable result: after actual Product editor CSV import and Save, `BusinessSqliteStore.readSupplierProductPrices` must return exactly one matching product/supplier row with the normalized expected values and preferred status.
- Sync result: exactly one new `supplier_product_price` create event must identify that durable row. The independently read `payload_json` must carry the matching ID, product/supplier IDs, amount, currency, SKU, minimum quantity, lead time, notes and preferred flag. The event must remain unsynced and have exactly one matching `pending_sync_changes` row and one `sync_queue` row.

This candidate covers local sync event serialization and durable outbox staging for the indexed CSV import-and-save route. It makes no remote receive/ACK claim. The earlier W10 locator `test/runtime_audit_w10_pricing_test.dart` is absent from this checkout; this new fixture directly exercises the current owner route. No production code changed. Structural checks (`git diff --check`, evidence JSON parse) passed. No test, analyzer, build, app, runtime, or Actions execution occurred.
