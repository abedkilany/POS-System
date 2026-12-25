# M02-W2 continuation 43

**Prior head:** `f522caa43d641610e446df0cecd089d3227e8d32`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** candidate remains `NOT_RUN`; no test, analyzer, build, or app execution. Structural CSV/JSON validation and `git diff --check` only.

## INV-031.physical_reads_writes candidate

Extended the W2-owned transfer draft witness at `test/runtime_audit_w12_traceability_test.dart:585-607`. After the rendered add action shows one draft line, the test reads `warehouse_transfer_orders` count and independently queries `warehouse_inventory` by store, warehouse and product. It expects zero durable orders and quantity five before submit. The observed physical boundary is scoped to local draft creation; it does not claim an order or inventory mutation occurred. This supplies the direct observer missing from the previous UI-only locator. Keep the row PARTIAL / NOT_RUN pending independent review.
