# INV-002.failure_atomicity — manager review 01 (held for source mapping)

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** **not eligible for acceptance submission yet** because the central row's description and required source reference identify different owner methods.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. The manager review does not change the central ledger.

## Evidence and mismatch

- The central row labels `INV-002.failure_atomicity` as “Set sale warehouse; Settings,” but its `required_evidence` points to `lib/data/app_store_pricing_costing_policy.dart:486-580`, which is `setInventoryCostingMethod`.
- W3 candidate `796503ea2a6bc99a372256e343de43852cfee383`, file `test/runtime_audit_t01c_m02_w3_sale_warehouse_failure_test.dart`, selector `AUD-T01C-M02-W3-INV-002-FA-01 failed sale warehouse setting write preserves preimage`, lines `11-75`, SHA-256 `6bb0cb447c90dacf77a7687137b6c84e3f39c625afa39da3e7870b8651929951`, directly tests `setSaleWarehouseId` in `lib/data/app_store_core_loading.dart:543-566`. It injects failure for the generated sale-warehouse key and checks getter plus typed and compatibility values remain the prior selection.

The candidate is strong for the description-named sale-warehouse route, but not for the method named in the indexed source reference. Central clarification is required before determining whether this closes INV-002 or whether a separate costing-method witness is needed. Keep the candidate as useful evidence and do not count it as acceptance meanwhile.
