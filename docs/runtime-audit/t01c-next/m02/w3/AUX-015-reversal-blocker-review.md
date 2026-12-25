# AUX-015.reversal technical blocker review

Follow-up static review of `ProductCostRepairService`. No tests or runtime actions were run; execution remains `NOT_RUN`.

`repair()` wraps purchase-batch and manufacturing-batch recalculation plus product and product-cost postimages in one forward SQLite transaction. `_updateBatchCost` reads `currentCost` only to calculate a journal `valueDelta`; it updates the batch cost and creates an `inventory_batch_revaluation` journal with `cost-repair-<batchId>` reference. The repair also rewrites product/product_cost rows and manufacturing movement/order projections. Its result exposes aggregate counts, not a repair operation ID or prior-state snapshot.

A general journal reversal can compensate the ledger lines, but does not restore batch unit costs, product costs, product_cost rows, or manufacturing projections together. No ProductCostRepairService inverse/recovery method or retained attributable preimages were found. A test that guesses old rows would define a new contract. Keep `AUX-015.reversal` MISSING / NOT_RUN until the owner defines the compensation boundary and the implementation exposes attributable original values.

References: `lib/features/maintenance/product_cost_repair_service.dart:47-80,99-152,360-406,533-577`; `lib/core/services/accounting_service_inventory_mutations.dart:166-236`; `lib/core/services/accounting_service_journal_reversals.dart:377-549`.
