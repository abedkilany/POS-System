# PRD-001 and PRD-021 failure atomicity — manager review 01

Central baseline is `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`; both rows remain `PARTIAL / UNRESOLVED / NOT_RUN`. No test, analyzer, build, app, runtime, or Actions execution occurred. This is a static source-and-assertion review, not a claim that either candidate passed.

## PRD-021.failure_atomicity

- **Manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT`; candidate is eligible as a suspected-defect proposal, not acceptance.
- **Owner route:** `deleteSupplierProductPrice` in `lib/data/app_store_supplier_insights.dart` updates `_supplierProductPrices` and records a delete sync change before awaiting `_saveDirty`.
- **Candidate:** W3 test revision `479c2d6b9b5c15ebced251b962db017e90cd3960`, `test/runtime_audit_t01c_m02_w3_supplier_price_delete_failure_test.dart`, selector `AUD-T01C-M02-W3-PRD-021-FA-01 failed supplier price delete exposes split state`, lines `14-130`, SHA-256 `ae08063863f594f43049421d3f703a888d07b677b52777a0ccb4e3cdf24e3259`.
- **Evidence boundary:** A temporary SQLite trigger fails the supplier-price tombstone update. The candidate compares the still-active durable row with the missing in-memory projection and checks matching pending-sync, sync-event, and in-memory delete-change counts before and after. The assertion outcome is unverified. Scope is only this delete-write failure.

## PRD-001.failure_atomicity

- **Manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT`; candidate is eligible as a suspected-defect proposal, not acceptance.
- **Owner route:** `addOrUpdateProduct` in `lib/data/app_store_catalog_parties_expenses.dart` mutates and indexes the product, records the create change, then awaits `_saveDirty`. SQLite dirty business-row persistence and sync persistence are separate writes in `lib/data/app_store_persistence_sync_core_dirty_writes.dart`.
- **Candidate:** W3 test revision `453f5e417875c00e84b050ee81c62c692319e721`, `test/runtime_audit_t01c_m02_w3_product_create_failure_test.dart`, selector `AUD-T01C-M02-W3-PRD-001-FA-01 failed product insert exposes split state`, lines `11-97`, SHA-256 `144cb89e4dbd139fcf064660147394c161fe74521c602e200b6c245f5378e1a3`.
- **Evidence boundary:** A temporary trigger fails only the matching product insert. The candidate compares absent durable product row with present AppStore product and checks matching pending-sync, sync-event, and in-memory create-change counts before and after. The assertion outcome is unverified. Scope is only zero-stock product-row insert failure; derived rows and opening-stock creation are not claimed.

Neither candidate is an `ACCEPTED_NOT_RUN` scoped direct witness. Preserve both as defect hypotheses for owner remediation/decision; central ledger remains unchanged.
