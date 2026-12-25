# M02-W2 continuation 117

**Prior head:** `32ca630c282b8fbea9552a3718d57c27ec9f206a`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test scope review and structural checks only. No test, analyzer, build, application, or runtime execution. `INV-003.cross_module` remains PARTIAL / NOT_RUN.

## INV-003 setter-to-accounting receiver gap

`setInventoryCostingMethod` validates the typed method, loads costing state, and in SQLite mode transactionally rebases inventory cost layers/history and writes the method (`lib/data/app_store_pricing_costing_policy.dart:486-560`; layer helpers `lib/data/app_store_pricing_costing_layers.dart:4-77`). That setter does not invoke AccountingService. The separate sale-layer test creates purchases and a sale in Batch mode and verifies batch allocations plus COGS/inventory journal lines, but it does not call the method setter (`test/runtime_audit_sale_cost_layers_test.dart:70-150`).

Therefore the available accounting witness is not an operation-to-receiver witness for a costing-method transition. No downstream accounting reclassification/posting effect is established for this setter, so keep PARTIAL pending a transition-driven receiver assertion. Do not infer cross-module coverage from adjacent sale behavior.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully; no claim was added.
