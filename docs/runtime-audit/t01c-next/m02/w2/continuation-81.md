# M02-W2 continuation 81

**Prior head:** `60b1d660ae5f446480a4a17f6a97e3d84fbe282d`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review only. No test, analyzer, build, application, or runtime execution. `PRD-019.physical_reads_writes` remains PARTIAL / NOT_RUN.

## PRD-019.physical_reads_writes candidate scope review

The existing candidate (`test/runtime_audit_product_catalog_test.dart:268-321`) directly reads `inventory_batch_balances` joined to `inventory_batches` and compares the persisted quantity, carrying value, and batch count to `ProductCostSnapshot` output. This is independent physical evidence for the inventory-cost portion.

The owner has a second persisted input path: its latest-purchase query joins `inventory_batches` and `stock_movements`, filters purchase-receive movements and reversals, and deterministically ranks the latest remaining purchase (`lib/data/app_store_pricing_costing_policy.dart:86-143`). The candidate does not query or assert the `lastPurchaseUnitCost` field derived from those rows. Therefore its physical trace does not cover the full persisted read set of the snapshot; kept PARTIAL and added the exact refs. No test was run.
