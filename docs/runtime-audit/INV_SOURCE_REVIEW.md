# INV source review notes (T01a)

Baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. Source-derived applicability does not claim runtime success.

- **INV-001 warehouse create:** `app_store_warehouse_cash.dart#L9-L110` creates shared warehouse identity used by inventory, transfers and commerce. Input/persistence boundaries apply; no monetary calculation occurs.
- **INV-002 sale warehouse / INV-003 costing method:** `app_store_pricing_costing_policy.dart#L486-L580` persists selection policy; warehouse resolution affects Sales/Inventory, and costing policy changes downstream valuation. Invalid configuration, cross-domain, persistence/sync, and for costing calculation axes apply.
- **INV-004 manual stock adjustment:** `app_store_inventory_adjustments_waste.dart#L4-L150` requires a tracked product, deduplicates by operation reference and transactionally writes stock/batch/cost movements. Quantity and valuation are applicable.
- **INV-005 edit adjustment:** `app_store_inventory_adjustment_edit.dart#L9-L150` requires nonempty stable operation ID/nonzero finite delta and uses a transactional versioned pipeline to reverse active movements and append a revised family member.
- **INV-006/007 waste/loss create/delete:** `app_store_inventory_adjustments_waste.dart#L347-L410` and `app_store_inventory_purchase_movements.dart#L4-L95` change stock and accounting/cost references with reversal paths.
- **INV-008 expiry batch status:** `app_store_inventory_count_reversal_batches.dart#L286-L365` changes batch status, which affects stock allocation eligibility; there is no amount calculation in the status setter.
- **INV-009 adjust batch stock / INV-010 reverse batch adjustment:** `app_store_inventory_count_reversal_batches.dart#L366-L455` and `app_store_inventory_batch_reversal.dart#L4-L110` validate product/batch/movement state and coordinate stock, batch/cost and accounting journal mutations.

All 13 INV historical unknowns were individually re-reviewed and remain OPEN. Warehouse/costing config, count reset, transfer, and view R fields need the accepted reversal/read-only criterion. Print/export W fields cannot establish OS spool/recipient artifact completion from application code. Cell-level findings and source references are in `obligations.json`.

## INV-012–018: count and transfer operations

- **INV-012 create count session / INV-013 record count / INV-014 reset line:** `app_store_inventory.dart#L1-L150` snapshots tracked products/warehouse balances, rejects invalid session/product/quantity state, and persists count-session lines. Session creation and line edits do not calculate final variance; approval is separate.
- **INV-015 approve count:** `app_store_inventory.dart#L151-L220` requires an open session with counted lines, rejects aggregate counts for expiry-tracked products, and transactionally derives stock/accounting variances; writes stock movements, batch and journal state and sync data.
- **INV-016 reverse approved count:** `app_store_inventory_count_reversal_batches.dart#L4-L220` requires approved state, validates downstream stock/cost dependencies, writes inverse stock movements and accounting journal reversal transactionally, then persists sync.
- **INV-017 cancel count session:** `#L225-L285` changes only an open unapproved session to cancelled; it does not post variance or stock/accounting effects.
- **INV-018 create transfer order:** `app_store_warehouse_cash.dart#L110-L245` validates distinct existing warehouses, nonempty/unique product lines, positive quantities and tracked products; it resolves unit quantities/costs then transactionally writes paired transfer movements and a pending-sync order.

Count draft/sync boundaries are distinct from approval/reversal. Approval and transfer outcome assertions remain unexecuted.

## INV-019–034: transfer edit, views, outputs and draft lines

- **INV-019 one-line transfer:** registry-scoped UI route delegates to the same transfer-order validation/stock movement contract as INV-018; no independent service was found. It is treated as a single-line variant of that operation, with source route `warehouse_transfer_page.dart#L106-L245` and service `app_store_warehouse_cash.dart#L110-L245`.
- **INV-020 edit transfer:** `app_store_warehouse_cash_transfer_edit.dart#L4-L160` requires valid order ID, distinct warehouses, nonempty lines, completed status and expected version; it reads active movement family and uses a posted-document transaction to reverse/repost transfer effects.
- **INV-021–024, INV-028/029/033/034:** warehouse stock balance, transfer/movement history, batch details, integrity check and waste/loss history are read/review boundaries. Stock quantities/expiry/integrity values may be derived; these routes do not post stock movements. Catalog/warehouse joins apply where source shows them.
- **INV-025/026/027:** warehouse inventory print, transfer print and expiry CSV export build external PDF/file output. Empty/source-data and output failures apply; there is no stock transaction or reversal/sync write in the output handler. External artifact completion remains outside code.
- **INV-030/031/032:** warehouse transfer draft line add/remove/edit handlers mutate unsaved UI form state. Product/unit/positive quantity and base-quantity boundaries apply; persistence begins at separate transfer-order create/edit operations.

Four read-only historical unknowns—INV-022.R, INV-028.R, INV-029.R and INV-033.R—were resolved N/A because exact bounded source routes query/display only and do not mutate source state. The remaining nine INV unknowns remain OPEN for config/count/transfer reversibility or external output evidence. Ledger open count is now 326, recounting from the 331 unique historical cells.

## INV-011/030–034 and lifecycle follow-up

- **INV-011 review auto-correction:** `app_store_inventory_count_reversal_batches.dart#L248-L285` accepts an existing `auto_correction` movement, no-ops an already-reviewed row, persists reviewer/time/note and records a sync change. It does not change stock quantity or accounting state.
- **INV-030/031/032 transfer draft lines:** `warehouse_transfer_page.dart#L106-L148` and `#L587-L618` are unsaved form changes, not independent stock writes. Add/remove/edit inverse interactions are applicable within the draft form.
- **INV-012 count-session create / INV-013 count entry / INV-014 reset / INV-017 cancel:** count draft state is saved locally; explicit sync changes arise in later approval/reversal. Count-line reset/cancel same-ID restore semantics remain pending under OD-011.
- **INV-034 costing policy observation:** settings route is `settings_page_sections.dart#L482-L590`; it reads current/fixed costing method and up to five history rows without changing policy. Read-only restart/sync/reversal are N/A at this observer boundary.

Across INV, 235 applicability slots now have direct source dispositions. Six reversal cells remain pending under OD-011. Four historical read-only R cells were resolved N/A; the other nine INV unknowns remain OPEN.

## Evidence-field reconciliation

Added source-specific evidence for INV-003 costing policy persistence/valuation use, INV-013 count-line concurrency, INV-015 count approval input and inventory/accounting writes, INV-017 lifecycle contention, and INV-034 settings observer reads. Applicability does not assert count, costing or stock behavior passed.
