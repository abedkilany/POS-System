# MFG source review notes (T01a)

Evidence target: baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. This is a source applicability review; it is not execution or behavior verification.

## BOM and order lifecycle

- **MFG-001 create BOM:** `lib/data/app_store_manufacturing.dart#L348-L447` checks the manufacturing permission, nonblank name, positive output/component quantities, product existence and self-component prohibition. It refreshes component unit costs, writes BOM payload transactionally on SQLite-authoritative mode, reconciles inventory accounts, records sync, invalidates caches and notifies. Calculation, catalog/account cross-module effects, persistence and sync apply. No successful behavior is claimed.
- **MFG-002 edit BOM:** `#L448-L557` requires an active BOM, validates fields/products and component costs, conditionally reconciles inventory account classification, updates durable state and sync. Whether a same-ID prior version is considered reversible remains owner-bound (OD-012); MFG-002.R stays OPEN.
- **MFG-003 delete BOM:** `#L558-L619` is a soft delete (`isActive=false`, `deletedAt`) and reconciles inventory accounts before sync. It has no formula calculation. Its restore/reversal semantics remain owner-bound (OD-012); MFG-003.R stays OPEN.
- **MFG-004 estimate recipe cost:** `#L313-L347` reads product component costs and returns a copied BOM/cost; no durable write is in this method. Invalid/finite cost inputs and calculation apply. Retry, concurrency, failure atomicity, reversal, restart and sync do not apply to this bounded observer. The UI print route MFG-011 separately invokes the estimate.
- **MFG-005 start order:** `app_store_manufacturing_order_lifecycle.dart#L91-L178` validates permission, positive quantity, active BOM/output and resolves raw/finished warehouses, then persists an `in_progress` order and sync change. It does not consume or produce stock at start. Reversal meaning for an unposted order remains OD-012.
- **MFG-006 edit open order:** `app_store_manufacturing_order_lifecycle.dart#L4-L90` rejects missing/deleted and completed/posted/reversed orders; validates quantity and active BOM/output and warehouses; updates the order and sync. No stock movement is posted in this method. Draft edit reversal remains OD-012; MFG-006.R stays OPEN.
- **MFG-007 delete order:** `app_store_manufacturing.dart#L620-L682` soft-deletes only non-posted orders and explicitly refuses completed/reversed/posted orders. It persists a delete sync event. No calculation or inventory cross-post is shown. Draft-delete reversal remains OD-012; MFG-007.R stays OPEN.

## Posting, accounting and reversal

- **MFG-008 complete order:** `app_store_manufacturing_completion.dart#L4-L730` validates and processes actual component consumption, output and waste; source includes batch allocation, cost valuation, stock movements, manufacturing journal, order state and sync. SQLite-authoritative writes are inside a transaction. Calculation, stock/accounting effects, cross-module boundaries, invalid inputs, replay/idempotency, concurrency, failure atomicity, reversal, restart and sync are applicable. Related authored scenarios are obligations, not passing results.
- **MFG-009 edit completed order:** `app_store_manufacturing_completed_edit.dart#L4-L360` requires authoritative SQLite, checks status/version/dependencies, reverses operational/accounting effects, reposts edited completion and verifies persisted state inside a posted-document pipeline. The recalculation, stock and ledger effects apply. Applicability is distinct from behavioral proof.
- **MFG-010 reverse order:** `app_store_manufacturing_reversal.dart#L4-L340` requires permission, reason, authoritative SQLite and completed status, checks downstream movements/FIFO basis, records inverse stock effects and accounting reversal, then syncs. Calculation/valuation, dependency boundaries, idempotency, transaction/restart/sync and reversal apply.

## Views and print routes

- **MFG-011 print BOM:** `manufacturing_page_methods_01.dart#L332-L349` derives an estimated BOM and calls `ManufacturingPdfService.printBillOfMaterials`, with UI error display. Reads/calculation and invalid/empty output boundaries apply. Printer/OS delivery is not established by source. MFG-011.R is N/A because this route does not mutate business state.
- **MFG-012 print selected orders:** `#L352-L410` filters visible orders by UI selection and invokes print options/output. It has no persisted business write. External print completion is unobserved. MFG-012.R is N/A for the same direct read/output boundary.
- **MFG-013 order details:** `manufacturing_page_methods_02.dart#L588-L670` reads order fields and associated BOM components for display. It does not update business state. Derived displayed totals/cost fields are read from the order; output is a dialog.
- **MFG-014/015 recipe component add/remove:** `manufacturing_page_methods_02.dart#L218-L236` mutates dialog-local component selection and quantity controllers. Persistence is a later BOM create/edit call. Physical persistence, restart and sync are N/A for these bounded UI actions; this does not establish a saved recipe change.

## Residuals

Six lifecycle reversibility cells (MFG-001/002/003/005/006/007) stay PENDING under OD-012. Four historical R cells MFG-002.R, MFG-003.R, MFG-006.R and MFG-007.R remain OPEN pending the same decision. MFG-011.R and MFG-012.R were individually reviewed and resolved N/A based on their read/output-only source routes. No test was edited or run; all case execution remains NOT_RUN.

## Residual evidence sweep

Resolved additional direct-source cells: MFG-008.R and MFG-010.R are REQUIRED because completion/reversal paths include explicit stock and journal reversal effects; MFG-004 cross-module is REQUIRED because cost estimation reads component inventory valuation; MFG-007 cross-module is N/A for the bounded soft-delete of an unposted order with no stock/accounting repost; MFG-012 calculation and cross-module are N/A for formatting the supplied selected-order list. Draft CRUD reversal cells remain open under OD-012.

## Evidence-field reconciliation

Added direct evidence for MFG-001 BOM validation, persistence and follow-on account/sync boundaries and MFG-008 completion concurrency against shared stock/order state. No manufacturing order was run.
