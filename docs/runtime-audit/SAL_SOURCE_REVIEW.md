# SAL source review notes (T01a)

Baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. Applicability dispositions below follow direct source paths. They do not claim runtime outcomes.

- **SAL-002 hold cart:** `sales_page_held_carts_scanner.dart#L106-L149` requires seller access and a nonempty cart, snapshots draft lines, clears the active draft and serializes held-cart JSON. Calculation is N/A; catalog linkage is REQUIRED because restore resolves product IDs/units against current catalog state.
- **SAL-003 restore held cart:** `sales_page_held_carts_scanner.dart#L154-L202` blocks if the active cart is occupied, skips missing/inactive products, rebuilds units using current sale price, and consumes the held entry only after a nonempty restore. Invalid-boundary, calculation and cross-module are REQUIRED.
- **SAL-004 clear cart:** `sales_page_shortcuts_cart.dart#L298-L322` is a confirmed in-memory draft clear; it no-ops on empty state. Invalid-boundary is REQUIRED; calculation and cross-module are N/A for this bounded handler.
- **SAL-014 quick-product grid:** `sales_page_quick_products.dart#L138-L160` provides an edit snapshot/cancel path; `#L338-L370` persists page preferences. Invalid-boundary and catalog cross-module are REQUIRED; calculation is N/A.
- **SAL-017 remove sale cart line:** bounded remove handler is `sales_page_shortcuts_cart.dart#L138-L174`; it mutates a draft line and does not post a sale.
- **SAL-018 delete held cart:** `sales_page_held_carts_scanner.dart#L208-L246` removes a selected held entry and serializes the remaining list.
- **SAL-013 print invoice / SAL-019 share PDF / SAL-020 print credit note:** invoice history and credit-note routes delegate to `InvoicePdfService` (`sales_page_invoice_workflows.dart#L460-L507`, `sales_page_credit_notes_returns.dart#L75-L104`). OS spool completion or recipient-side delivery is not established by application source.

The eight SAL historical unknown cells (SAL-004.R, SAL-012.R, SAL-013.W, SAL-014.R, SAL-017.R, SAL-018.R, SAL-019.W, SAL-020.W) were individually re-reviewed and remain `REVIEWED_OPEN`. Source establishes no complete same-ID inverse for the draft/config/held-cart operations and cannot establish external print/share completion. This is not counted as resolution. Remaining SAL axes require continued review.

## SAL transactional slice: posting, cancellation, invoice settlement, refund

- **SAL-001 post sale:** `app_store_sales_returns_create_sale.dart#L1-L120` validates items and discount, prepares cost basis and totals/currencies, then the flow writes sale/inventory/accounting/payment state and records a sync change (`#L239-L345`). Cross-module, reversal and sync applicability are REQUIRED; actual outputs are unverified. Cancellation is a distinct registry operation with sensitive authorization, return guards and stock/accounting reversal (`app_store_sales_returns_cancel_sale.dart#L1-L100`).
- **SAL-006 cancel sale:** `app_store_sales_returns_cancel_sale.dart#L1-L100` rejects missing sale and posted-return cases, validates stock reversibility and performs coordinated sale/inventory/accounting updates. Invalid-boundary, cross-module, retry/concurrency/failure and sync are REQUIRED. This does not claim cancellation succeeded.
- **SAL-009 settle invoice:** `app_store_warehouse_cash_settlement.dart#L168-L268` checks amount/discount bounds, sale status and balance due; passes an idempotency key into receipt allocation, optionally binds a cash drawer, refreshes accounting and records a sync change. Invalid-boundary, calculation, cross-module, retry/concurrency/failure and sync are REQUIRED.
- **SAL-011 refund sale cash:** `app_store_warehouse_cash_transfers_refunds.dart#L483-L559` derives refundable entitlement from returns/overpayment/unallocated cash/cancellation state, rejects invalid or excessive requests through the voucher service, and uses a cash context. Invalid-boundary and calculation are REQUIRED. The voucher service transaction and its exact retry/sync guarantees remain separately traceable.

These decisions are applicability classifications only. No source inspection has been treated as evidence of a passing test.

## SAL-005/007/008/010/015/016

- **SAL-005 edit posted sale:** `app_store_sales_returns_edit_sale.dart#L1-L105` validates nonempty items and expected version inside a database transaction, then coordinates sale/inventory/accounting revisions and sync. Invalid-boundary, calculation, cross-module, retry/concurrency/failure, reversal and sync applicability are REQUIRED.
- **SAL-007 create return:** `app_store_sales_returns_create_return.dart#L1-L165` guards sale state and requested quantities, distributes returns across original lines, prorates discount and normalizes credit amount. Its later persistence path coordinates inventory, sale, credit note, ledger/journal and sync state. These axes are REQUIRED; no outcome is asserted.
- **SAL-008 edit return / SAL-010 cancel return:** `app_store_sales_returns_edit_return.dart#L1-L130` and `app_store_sales_returns_cancel_return.dart#L1-L115` require the authoritative store and validate note ID/version/state, source sale and return ordering. Both coordinate return quantity/amount recalculation, inventory/batches, sale and accounting state in transactions, with sync updates. Their applicable boundary/calculation/cross-module/reversal/sync axes are REQUIRED.
- **SAL-015 add product to cart:** `sales_page_sale_payment.dart#L156-L220` gates selling permission, handles empty/not-found barcode lookup and resolves product sale-unit/current price. The operation is a draft mutation; retry/concurrency/failure atomicity are N/A at this operation boundary because posting is separately indexed as SAL-001.
- **SAL-016 change cart quantity:** `sales_page_shortcuts_cart.dart#L126-L174` checks line indexes and mutates draft quantity/removal state. Amount and product linkage are applicable; durable retry/concurrency/failure are N/A for the in-memory handler.

## SAL view/print/share and residual applicability

- **SAL-012 invoice history:** `sales_page_invoice_workflows.dart#L294-L430` queries/displays sale summaries and credit notes with search/load-more and a fallback view. The view itself does not calculate business values or mutate records; the corresponding calculation/cross-module/retry/concurrency/failure/reversal/restart/sync axes are N/A. Query empty/error/fallback boundaries are REQUIRED.
- **SAL-013 invoice print:** `invoice_pdf_service_impl_01.dart#L90-L150` renders/prints from sale/profile input. Monetary formatting and PDF/OS print boundaries are REQUIRED. Business-state retry/concurrency/failure-atomicity/reversal/restart/sync are N/A; the physical print outcome is outside code. SAL-013.W remains OPEN.
- **SAL-019 share/export PDF:** `sales_page_invoice_workflows.dart#L489-L506` delegates to PDF generation and platform sharing. Source/render and platform input/output boundaries apply; retries and concurrent launches can duplicate external invocations, while business failure atomicity, reversal and sync are N/A. SAL-019.W remains OPEN because recipient delivery is external.
- **SAL-020 print return:** `sales_page_credit_notes_returns.dart#L75-L104` routes credit-note print to the same PDF/print service. Monetary rendering and external print boundaries apply; business-state persistence axes are N/A. SAL-020.W remains OPEN.
- **SAL-018 held-cart deletion:** `sales_page_held_carts_scanner.dart#L208-L246` removes matching local draft state, serializes the remaining list, and does no monetary calculation or other domain write.

SAL-002/003/004 and SAL-014/015/016/017 local/draft persistence axes were also classified where source boundary was explicit. Remaining SAL pending axes are chiefly R/reversal applicability for draft mutations and SAL-009/SAL-011 financial reversal/sync boundaries. These stay open pending specific evidence; they are not hidden by N/A.

## Evidence-field reconciliation

Added direct authorization evidence for SAL-002 hold-cart access, SAL-019 invoice share permission, and SAL-020 credit-note print permission; added direct sale-return persistence/cross-module evidence and refund voucher, ledger, idempotency, concurrency and transaction boundary reasons for SAL-007/011. All remain applicability decisions; no refund was executed.
