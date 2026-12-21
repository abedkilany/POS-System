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
