# PRD source review notes (T01a)

Baseline: `02b8cef554d2caf26b485b6813e366963d97ee49`. This batch inspected source for all 27 PRD rows and adjudicated synchronization applicability only where a direct sync-change persistence boundary was visible. It does not certify runtime behavior, test coverage, or successful execution.

## Source findings relevant to the sync axis

- Product create/edit (PRD-001/002) reaches `AppStore.addOrUpdateProduct`: permission check, normalization/validation, product index mutation, derived price/cost entry creation, sync change recording, dirty product/sync persistence, and optional opening-stock creation. The opening-stock path has a SQLite transaction for batch and stock movement writes, followed by cache/sync work. Sources: `lib/data/app_store_catalog_parties_expenses.dart:74-171,225-370`; `lib/features/products/products_page_methods_03.dart:207-277`.
- Product deletion (PRD-003) checks references in sales/purchases/stock movements, soft-deletes the product and related supplier prices, records sync changes, then persists product/supplier-price/sync state. Source: `lib/data/app_store_catalog_parties_expenses.dart:383-425,427-464`.
- Category, brand, and unit create/edit (PRD-004/005/007/008/010/011) each normalize/validate a catalog item, propagate renames into products, record a sync change, and save catalog/product/sync state. Their paired replacement/delete rows are separately indexed but remain pending until their exact handler paths are reviewed. Sources: `lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:201-276` and the function-specific links in `obligations.json`.
- Product base-price/list/bulk adjustment/override mutations (PRD-013 through PRD-017) persist price/history data. The inspected paths do not show the same explicit sync-change recording boundary; sync applicability remains PENDING pending a trace through the registered sync mechanism.
- Supplier price add/update/delete (PRD-020/021) updates supplier-price rows, change history/preferred-row state where applicable, records sync changes, and saves supplier-price/sync data. Sources: `lib/data/app_store_supplier_insights.dart:212-365`.
- CSV supplier-price import (PRD-025) builds draft rows in memory; the product editor later persists through `addOrUpdateSupplierProductPrice` and deletion of omitted rows. The actual persistence boundary is recorded as the source for its sync applicability.
- Extra sale-unit changes (PRD-026/027) are collected as product-editor drafts and later persisted through product price writes in `_saveProductPriceDrafts`; whether that reaches the registered synchronization mechanism remains PENDING.

## State after this batch

`sync` applicability was marked REQUIRED for 14 rows with direct synchronization persistence evidence. PRD-013–017, PRD-018/019/022/023/024, and PRD-026/027 remain pending where the inspected path did not establish the full sync boundary. PRD-009 also retains a source-to-index mismatch: the traced replacement/deletion handler accepts category and unit, not brand. The 25 PRD unknown ledger cells remain individually OPEN. Calculation, cross-module, retry, concurrency, failure-atomicity, reversal, restart, invalid-boundary, and other pending applicability decisions still need per-operation review. The group is not closed.


## Cross-module applicability batch

Fourteen PRD rows are now REQUIRED for `cross_module` because their exact code paths cross catalog/product, product/pricing, or product/supplier-price state. Each decision has path-specific links and rationale in `obligations.json`. PRD-009 remains unresolved because its indexed description names brand replacement/deletion while the traced handler rejects brand and accepts only category/unit. This is recorded as a scope mismatch, not treated as N/A. The group remains open.


## Calculation applicability batch

For PRD rows with direct monetary, quantity, or conversion behavior, `calculation` is REQUIRED (product save/opening stock, base/list/bulk pricing, overrides, supplier price, sale-unit conversion). Direct catalog CRUD, soft deletion, history display, print rendering and quick-grid insertion were set N/A where the bounded path contains no numeric transformation. PRD-019 (cost snapshot), PRD-022 (price comparison/history), and PRD-025 (CSV price import) remain pending because the indexed read/import scope requires more exact lineage before deciding whether this axis applies.


## Invalid-boundary applicability batch

Sixteen operations are now REQUIRED for `invalid_boundary` where source code validates payloads, IDs, range/format values, supported types, replacement state, or malformed stored input. PRD-022 remains unresolved because its indexed function has no direct UI call in the retrieved source and the bounded service scope still needs full definition. Other rows already resolved on this axis were retained. The group is not closed.


## Retry and concurrency applicability batch

Retry/idempotency is REQUIRED for 22 pending persistent mutation or print paths and N/A for the two explicitly read-only price-history/cost-snapshot paths; PRD-001 was already REQUIRED. Concurrency is REQUIRED for the 25 traced operation scopes that read or mutate shared product/catalog/pricing/supplier-price or print state. PRD-009 (brand replace/delete mismatch) and PRD-022 (unverified direct route) remain pending. These are applicability decisions only and do not assert safe retries, locking, or successful concurrency behavior.


## Failure-atomicity applicability batch

Nineteen persistent mutation paths are REQUIRED for failure-atomicity applicability because they update related business/sync state or cross an awaited persistence boundary. Read-only history/cost views and the CSV draft-construction path were set N/A at their bounded boundary. PRD-023 print output remains pending because output failure behavior needs an exact boundary; PRD-009 and PRD-022 remain scope questions. No atomicity behavior is claimed.


## Cross-module, restart and sync follow-up

Cross-module applicability now covers the remaining traced pricing/history/PDF/quick-grid/sale-unit paths. Restart is REQUIRED for persistent price adjustment, history, cost and price-list printing paths. Sync was resolved only where the source is explicit: read-only history/cost/print and local quick-grid preference are N/A; supplier-price CSV and sale-unit product save are REQUIRED through their sync-recording persistence paths. PRD-013–017 remain pending until the product-price outbound sync boundary is traced; PRD-009/022 remain open.


## Individual review of 25 literal-unknown cells

Issue #15 comment 7847801642 was retrieved from GitHub and its exact PRD residual list cross-checked against the 25 ledger IDs. Each `PRD-*.R`, `.T`, and `.W` cell now has an individual `REVIEWED_OPEN` finding and cell-specific code/comment evidence in `obligations.json`. The bounded source trace found no same-ID prior-state inverse for R cells, incomplete consistent transaction proof for T cells, and an external print/spool boundary for PRD-023.W. The findings do not justify filling the mask from absence alone. PRD-009 and PRD-022 are also flagged as scope-candidate rows. All 25 remain OPEN.

## Residual applicability evidence sweep

Resolved PRD-009 calculation N/A from brand metadata/archive paths. PRD-022 purchase-price history/comparison is a read-only product/supplier query: input/cross-domain boundaries apply; retry, concurrency, failure atomicity, reversal, restart and sync do not apply to the observer. PRD-023 price-list print failure atomicity is N/A for external output and its invalid/empty boundary is REQUIRED. PRD-025 CSV row import is parsing into product-editor draft state, with no derived amount calculation in the helper. PRD-027 removal of an extra unit draft has a form-boundary requirement. PRD-013–017 sync applicability remains open pending the existing evidence threshold because a price persistence write alone does not establish the accepted app-sync contract.

## PRD pricing sync applicability residual

PRD-013–017 write product price/history/override records through the catalog pricing service. Their respective source paths, the `products_customers_suppliers` unified snapshot collections, and Direct snapshot application flow establish sync applicability, so all five sync slots are REQUIRED. This does not claim successful transport, merge safety or conflict behavior. PRD-009 remains a source-index scope mismatch under OD-003.

## Evidence reconciliation and scope gate

Added cell-level reasons and exact source evidence to 18 approved PRD cells across category/brand/unit edits, supplier pricing, cost/price history, quick-grid storage and CSV draft import. PRD-009 remains a brand-replace/delete index mismatch: all seven previously approved applicability statuses for that F-ID were returned to PENDING because the traced handler only supports category/unit and cannot substantiate the indexed brand operation. This raises the global pending count and is intentional until the owner resolves the registry scope.
