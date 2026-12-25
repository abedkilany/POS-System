# M02-W2 continuation 33

**Prior head:** `40ddac427d6373adb9287022a6c4e602f4ab1df1`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## INV-003.calculation remains PARTIAL

Changing to FIFO rebases inventory cost layers inside the same transaction that persists method history and the current method (`lib/data/app_store_pricing_costing_policy.dart:524-560`). Subsequent sale-cost resolution consumes eligible layers in creation order and derives a unit cost from total consumed layer cost and quantity (`lib/data/app_store_pricing_costing_layers.dart:4-77`).

The current costing transition test, `test/runtime_audit_stock_settings_test.dart:75-126`, checks method history count, one active row, reasons, and method selection; it does not seed layer values or assert a fixture-derived valuation result. The W2 normal candidate queries the transition row and snapshot, while the W11 transition cases cover concurrency, restart, failure, and permissions. Separate sale-cost tests cover sale calculations but do not bind expected amounts to this transition. No existing witness therefore certifies the costing-method calculation axis. The row remains `PARTIAL` / `NOT_RUN` pending a deterministic layer fixture and exact expected inventory/cost result after the transition, followed by independent review.
