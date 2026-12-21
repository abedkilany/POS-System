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
