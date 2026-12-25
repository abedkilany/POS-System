# M02-W2 continuation 46

**Prior head:** `4b517cddb21fe5af6cdec6452281f4ed630ff154`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** candidate remains `NOT_RUN`; no tests, analyzer, build, or app execution. Structural CSV/JSON validation and `git diff --check` only.

## INV-031.normal and INV-031.reversal W2 candidate

The indexed operation is removal of a product from the warehouse-transfer draft. In `test/runtime_audit_w12_traceability_test.dart:693-708`, the test taps the rendered delete control for the same draft line created earlier. It observes the affordance disappear, cart count and total return to zero, the product remain in the catalog, source stock remain five, and no durable transfer order appear. This covers normal successful removal and its local inverse. `lib/features/inventory/warehouse_transfer_page.dart:106-148` owns the add/remove in-memory cart behavior.

The existing test referenced `_warehouseQuantity` without a local helper definition. Added a small test helper at `:54-69` that independently reads `warehouse_inventory` by store/warehouse/product so existing draft checks have an explicit SQLite observer. No application source changed. Both rows remain PARTIAL / NOT_RUN pending independent review. The inverse scope is local draft state only; it does not claim a reversal of a posted transfer or persistent reversal links/history.
