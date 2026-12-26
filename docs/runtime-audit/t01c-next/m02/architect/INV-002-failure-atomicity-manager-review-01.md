# INV-002.failure_atomicity — manager review 01 (defect hypothesis; acceptance held)

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT` is supported as a source-backed, unrun hypothesis for the sale-warehouse SettingsPage callback. **Not eligible for acceptance** while the central mapping mismatch remains.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger remains unchanged.

## Exact route and conflicting invariant

The central row describes “Set sale warehouse; Settings,” but its `required_evidence` points to `lib/data/app_store_pricing_costing_policy.dart:486-580` (`setInventoryCostingMethod`). This mapping needs central clarification.

The description-named owner is `setSaleWarehouseId` in `lib/data/app_store_core_loading.dart:543-566`. It awaits persistence before notifying. The SQLite route writes the typed `settings` row and compatibility `local_key_values` mirror. The indexed UI callback is `_SaleWarehouseSettingsCardState._save` in `lib/features/settings/settings_page_cash_widgets.dart:28-54`: it sets `_selectedWarehouseId` before the write and its catch path shows an error without restoring that value.

## Candidate evidence

- **Direct failure witness:** revision `796503ea2a6bc99a372256e343de43852cfee383`, file `test/runtime_audit_t01c_m02_w3_sale_warehouse_failure_test.dart`, selector `AUD-T01C-M02-W3-INV-002-FA-01 failed sale warehouse setting write preserves preimage`, lines `11-75`, SHA-256 `6bb0cb447c90dacf77a7687137b6c84e3f39c625afa39da3e7870b8651929951`. A trigger aborts the exact setting write; getter, typed row, and mirror retain the old value.
- **Indexed consumer witness:** revision `ccabd0015002d671bf4936f5cef6804bc2a3777e`, same file, selector `AUD-T01C-M02-W3-INV-002-FA-02 failed SettingsPage dropdown save exposes local split state`, lines `99-180`, SHA-256 `d6923527f97aaf8970f66a2ab4ed5d936cfd3615d3d7e56b02aedf2f8d250c53`. It drives the actual dropdown with the exact SQLite trigger armed and asserts the requested value remains visible while the getter, typed setting, and mirror retain the prior value; the error snackbar is present.

Both candidates are unrun. Together with the exact source ordering, they support a suspected implementation defect: UI-visible warehouse selection can diverge from the persisted/owner selection after a failed save. Do not represent the predicted test outcome as observed.

## Scope and next step

Retain the defect proposal. Resolve the central required-source mismatch before accepting this as INV-002 closure; if the architect maps the indexed row to costing-method persistence, a separate witness is required. No central ledger change is made here.
