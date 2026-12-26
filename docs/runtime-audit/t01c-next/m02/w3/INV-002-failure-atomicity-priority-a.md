# INV-002.failure_atomicity — Priority A witness proposal

## Disposition proposal

- **Requirement/owner/lane:** `INV-002.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Current evidence:** direct setter witness plus an isolated SettingsPage dropdown failure candidate.
- **Proposed manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT`, pending execution and review; acceptance is held.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, or Actions command was run.

## Owner route and expected preimage

At production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `setSaleWarehouseId` in `lib/data/app_store_core_loading.dart:543-566` requires settings permission and awaits `LocalDatabaseService.setString` before notifying listeners. The SQLite service routes this scalar key through `BusinessSqliteStore.saveKeyJson`, which writes the typed `settings` row and compatibility `local_key_values` mirror (`lib/core/storage/sqlite/business_sqlite_store_purchase_reports.dart:809-832`). The indexed SettingsPage callback is `_SaleWarehouseSettingsCardState._save` in `lib/features/settings/settings_page_cash_widgets.dart:28-54`: it changes `_selectedWarehouseId` before awaiting the setter, catches failure to show a snackbar, and does not restore its local selection.

The direct test seeds a known prior value for the exact generated store/branch key and installs a temp trigger that aborts its next `settings` insert. After the rejected setter call, the getter, typed setting row, and compatibility mirror retain the prior selection.

The indexed consumer test drives the actual SettingsPage dropdown with a valid alternate warehouse while the exact trigger is armed. `_SaleWarehouseSettingsCardState._save` sets its local selected warehouse before it awaits the write, and the `catch` path only displays a snackbar. The candidate therefore expects the visible dropdown to show the requested warehouse while the store getter, typed `settings` row, and `local_key_values` mirror remain at the prior warehouse.

## Isolated witness

- **Test revision:** `796503ea2a6bc99a372256e343de43852cfee383`
- **File:** `test/runtime_audit_t01c_m02_w3_sale_warehouse_failure_test.dart`
- **Selector:** `AUD-T01C-M02-W3-INV-002-FA-01 failed sale warehouse setting write preserves preimage`
- **Relevant lines:** `11-75`
- **Full-file SHA-256:** `6bb0cb447c90dacf77a7687137b6c84e3f39c625afa39da3e7870b8651929951`
- **Fixture:** isolated Phase 5 SQLite store with an authorized settings manager and a known initial sale-warehouse selection.
- **Failure seam:** temporary `BEFORE INSERT ON settings` trigger scoped to the generated sale-warehouse key.
- **Independent checks:** the setter reports the injected failure; the selection getter, typed `settings` row, and `local_key_values` mirror each retain the known initial value.

Additional UI witness:

- **Test revision:** `ccabd0015002d671bf4936f5cef6804bc2a3777e`
- **Selector:** `AUD-T01C-M02-W3-INV-002-FA-02 failed SettingsPage dropdown save exposes local split state`
- **Relevant lines:** `99-180`
- **Full-file SHA-256:** `d6923527f97aaf8970f66a2ab4ed5d936cfd3615d3d7e56b02aedf2f8d250c53`
- **Independent checks:** expected UI dropdown value after failed callback versus the unchanged getter, typed `settings` row, and `local_key_values` mirror.

## Scope and limits

The test is unrun. Its UI candidate is a source-backed defect witness and is not an acceptance proposal. It deliberately exposes the mapped UI/service mismatch; central status remains unchanged until manager review and execution.
