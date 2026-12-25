# M02-W2 continuation 44

**Prior head:** `96d952b3656b95862b6569d9695a8dcea941b709`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review and authored witness only; evidence remains `NOT_RUN`. Structural checks only; no test, analyzer, build, or app execution.

## Independent W3 review: INV-030.reversal at `d38a4d0bd6f561ffbd32af7ac37591c96e52f7fe`

Reviewed the W3 claim in `m02/w3/evidence.json` against `lib/features/inventory/warehouse_transfer_page.dart:106-163` and the widget path in `test/runtime_audit_w12_traceability_test.dart:585-665`. The candidate covers the local draft line inverse: it adds one product draft, edits quantity, submits an over-available quantity and observes no durable order/stock change, then removes the line and observes cart count/total return to zero with product availability preserved. This matches the indexed local add/remove scope. Limitation: there is no posted transfer to reverse and no persisted reversal link/history; do not attribute this witness to posted transfer reversal or external accounting effects. I found no gap within the local draft inverse scope; recommend architect acceptance on that narrow scope. W3 ledger remains unchanged.

## INV-031.permissions W2 candidate

The widget witness at `test/runtime_audit_w12_traceability_test.dart:543-584` now asserts the explicit localized denial message and absence of draft controls/products for a session with no warehouse-management permission. The same route later allows the manager session with `inventoryWarehousesManage` to add the draft item (`:564-589`). Permission gate source is `lib/features/inventory/warehouse_transfer_page.dart:276-285`. This is scoped to the local draft route; no server-side or posted-transfer authorization is claimed. The row remains PARTIAL / NOT_RUN pending independent review.
