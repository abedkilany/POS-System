# M02-W2 continuation 34

**Prior head:** `f6ef7f3ed3c918ebc08509a76418fabd7214e3f2`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## INV-003.cross_module remains PARTIAL

The costing-method setter owns a transaction that updates/rebases inventory-cost layers and persists policy history/current method (`lib/data/app_store_pricing_costing_policy.dart:486-560`). Sale-cost resolution later consumes cost layers and derives the sale’s unit cost (`lib/data/app_store_pricing_costing_layers.dart:4-77`). The separate inventory-account classification reconciler reads general/raw/WIP/finished/merchandise accounts and ledger balances (`lib/core/services/accounting_service_inventory_setup.dart:395-430`); its discovered call sites are startup migration, purchase movement, and product-cost repair, not `setInventoryCostingMethod`.

`test/runtime_audit_sale_cost_layers_test.dart:70-150` verifies batch allocations and COGS/inventory journal amounts for sales under the default Batch method. It does not first drive a costing transition. Existing transition tests assert method/history, not the receiving sale/accounting result. No current witness joins a costing-method transition to a downstream module oracle, so the row remains `PARTIAL` / `NOT_RUN`. Closing it needs a deterministic layered inventory fixture, a transition, and an independently queried sale/ledger result that is attributable to that method; no accounting reclassification from the setter is inferred.
