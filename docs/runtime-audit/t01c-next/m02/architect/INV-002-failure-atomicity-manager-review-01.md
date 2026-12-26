# INV-002.failure_atomicity — manager review 01 (defect hypothesis; acceptance held)

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** the sale-warehouse candidate is relevant and supports a `PARTIAL / IMPLEMENTATION_DEFECT` hypothesis about the SettingsPage callback, but it is **not eligible for acceptance** yet.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger remains unchanged.

## Evidence and exact route

- The central row labels `INV-002.failure_atomicity` “Set sale warehouse; Settings,” but its `required_evidence` points to `lib/data/app_store_pricing_costing_policy.dart:486-580` (`setInventoryCostingMethod`). This source mapping needs central clarification before final axis closure.
- The description-named owner is `setSaleWarehouseId` in `lib/data/app_store_core_loading.dart:543-566`. W3 candidate `796503ea2a6bc99a372256e343de43852cfee383`, `test/runtime_audit_t01c_m02_w3_sale_warehouse_failure_test.dart`, selector `AUD-T01C-M02-W3-INV-002-FA-01 failed sale warehouse setting write preserves preimage`, lines `11-75`, SHA-256 `6bb0cb447c90dacf77a7687137b6c84e3f39c625afa39da3e7870b8651929951`, injects failure for the generated sale-warehouse setting key and checks the owner getter plus typed and compatibility values retain the prior value.
- The indexed SettingsPage route is `_SaleWarehouseSettingsCardState._save` in `lib/features/settings/settings_page_cash_widgets.dart:28-54`. It sets `_selectedWarehouseId` before awaiting the setter; the catch path shows an error but does not restore the prior local selection. Together with the exact setter failure witness, source order predicts UI selection diverges from the getter and durable preimage after a failed write.

## Disposition and next action

Retain this as a suspected `IMPLEMENTATION_DEFECT` with a concrete route and conflicting invariant, not as `ACCEPTED_NOT_RUN`. A small follow-up UI test should drive the dropdown callback with the existing SQLite trigger and assert the visible selection plus direct settings preimage after failure. Resolve the central required-source mismatch as part of exact requirement mapping; do not count INV-002 as closed meanwhile.
