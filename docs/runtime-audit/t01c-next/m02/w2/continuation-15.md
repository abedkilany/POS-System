# M02-W2 continuation 15

**Prior head:** `93ccb169cc40f853bfbf1fc295b4fc6305efb5e1`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only structural CSV parsing and `git diff --check` were used.

## New PARTIAL candidates

The existing product-cost snapshot witness now reads `inventory_batch_balances` joined to `inventory_batches` directly from SQLite, calculates total quantity, carrying value, and batch count, and compares those independently derived values with the `ProductCostSnapshot` result. It still checks the empty warehouse case. The source aggregation is in `lib/data/app_store_pricing_costing_policy.dart:30-89`; assertions are in `test/runtime_audit_product_catalog_test.dart:248-330`.

The W2 manifest now points `PRD-019.normal`, `PRD-019.calculation`, and `PRD-019.physical_reads_writes` to this witness. All three remain `PARTIAL` / `NOT_RUN`; no acceptance is claimed.
