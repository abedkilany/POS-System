# M02-W2 continuation 26

**Prior head:** `3d4fd2ca6cf8d98aaf8c840a9aabb32be78a1f35`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## PRD-002.normal source map; behavioral route remains open

`ProductsPage._openProductForm` is the indexed edit path: it opens `_ProductDialog`, then calls `widget.store.catalog.addOrUpdateProduct(result.product)` after a non-null form result (`lib/features/products/products_page_methods_02.dart:567-578`; the `ProductsPage` implementation resides in the split `methods_02.dart` part). The owner checks the existing product ID and edit permission, normalizes/validates, replaces the cached product, records an `update` sync event, and saves the dirty product state (`lib/data/app_store_catalog_parties_expenses.dart:78-176`).

The present `test/runtime_audit_product_catalog_test.dart:568-620` assertions inspect product editor source strings and its supplier-price draft actions; they do not open the product edit dialog or assert a changed product row. The available W3 product-create case calls the catalog owner directly and covers create, not the indexed product-edit route. No existing behavioral witness was found for editing through the ProductsPage form and observing the edited durable row. The W2 manifest now carries the precise route/owner/source-contract references; `PRD-002.normal` remains `PARTIAL` / `NOT_RUN` pending a behaviorally scoped edit-form witness and independent review.
