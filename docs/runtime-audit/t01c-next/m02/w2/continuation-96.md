# M02-W2 continuation 96

**Prior head:** `aa07fa6550ddd27487a5d243edbda462a13de857`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source review and structural checks only. No test, analyzer, build, application, or runtime execution. `PRD-002.normal` remains PARTIAL / NOT_RUN.

## PRD-002.normal product-create route gap

The indexed create UI route is `_openProductForm` (`lib/features/products/products_page_methods_02.dart:567-604`), gated by `canManageProducts` and driven by the Add Product control (`lib/features/products/products_page_methods_01.dart:247-252`). It opens `_ProductDialog`, then on confirmation saves the product and its optional price/supplier-price drafts.

The behavioral cases in `test/runtime_audit_product_catalog_test.dart` call `store.catalog.addOrUpdateProduct` directly; the Products page group later in that file checks source strings rather than pumping the create dialog (`:568-620`). This means the owning UI create action and its successful result are not behaviorally exercised by the current W2 witness set. Keep the row PARTIAL until the gated Add Product dialog route has a behavioral witness; no route result is inferred from direct-owner calls.
