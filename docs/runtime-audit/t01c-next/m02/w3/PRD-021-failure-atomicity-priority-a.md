# PRD-021.failure_atomicity — Priority A failure witness

## Disposition proposal

- **Requirement/owner/lane:** `PRD-021.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Proposed manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT`, pending execution and review.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, or Actions command was run.

## Source route and failure boundary

At production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `deleteSupplierProductPrice` in `lib/data/app_store_supplier_insights.dart:335-352` changes the in-memory price to a tombstone and records a delete sync change before it awaits `_saveDirty`. The SQLite hot path in `lib/data/app_store_persistence_sync_core_dirty_writes.dart:364-475` removes staged business rows before awaiting the entity upsert; the row persistence is a separate operation from queued sync writes. There is no owner transaction restoring the in-memory projection if the supplier-price upsert rejects.

## Isolated witness

- **Test revision:** `479c2d6b9b5c15ebced251b962db017e90cd3960`
- **File:** `test/runtime_audit_t01c_m02_w3_supplier_price_delete_failure_test.dart`
- **Selector:** `AUD-T01C-M02-W3-PRD-021-FA-01 failed supplier price delete exposes split state`
- **Relevant lines:** `14-99`
- **Full-file SHA-256:** `d591dee390bdf8b4f45332acfe69608a516218b2306b84dc01b1767269ae7f67`
- **Fixture:** one unique product, supplier, and persisted supplier-price row in the isolated Phase 5 SQLite fixture, with supplier-management permission.
- **Failure seam:** temporary SQLite trigger aborting the exact supplier-price tombstone update.
- **Independent checks:** after the route reports the injected write failure, direct SQLite still shows an active supplier-price row while the AppStore supplier-price projection no longer returns that row.

## Scope and limit

The test is a suspected defect witness: the predicted split follows from the inspected ordering of cache mutation and durable persistence. The assertion outcome is unverified and this is not an `ACCEPTED_NOT_RUN` proposal. The candidate is limited to delete-write failure; it does not claim queue recovery or cover errors in other supplier-price paths. Central status remains unchanged.
