# QUO source review notes (T01a)

Baseline: `02b8cef554d2caf26b485b6813e366963d97ee49`. The six quotation operations were traced through the dialog, commerce domain and data owner. This records applicability only; no runtime outcome is inferred.

- **QUO-001 create:** the dialog loads customer/product choices and constructs an in-memory draft; the data owner checks permission, non-empty items, discount/subtotal, positive quantity, non-negative price and product existence, then appends a quotation, records sync, and awaits persistence. Calculation, invalid-boundary, cross-module, retry, concurrency, failure and sync axes are REQUIRED.
- **QUO-002 convert:** UI confirmation calls conversion by quotation ID. The domain validates existence/deleted/already-converted states, creates a sale with quotation lines/discount/currency, then marks the quotation converted and records sync. Invalid-boundary/calculation/restart/sync applicability is REQUIRED; related write axes were already REQUIRED.
- **QUO-003 delete:** UI confirmation passes an ID; the data owner soft-deletes the quotation and records/persists sync. Invalid-boundary, cross-module, retry, concurrency, failure and sync are REQUIRED; calculation is N/A.
- **QUO-004 print:** the screen renders stored quantity and total into a PDF and dispatches external print. Cross-module, retry and concurrency are REQUIRED. Input validation/calculation/business failure-atomicity/restart/sync are N/A at this read/output boundary. Unknown R/T/W remain OPEN.
- **QUO-005 add item:** repeated selection increments quantity/base quantity and draft totals; it reads product catalog data but only updates local dialog state. Calculation, cross-module and retry are REQUIRED; invalid-boundary/concurrency/failure/sync are N/A at this callback boundary.
- **QUO-006 remove item:** removes a selected line from the local draft and changes totals; calculation/retry REQUIRED; invalid-boundary/cross-module/concurrency/failure/sync N/A at this callback boundary.

All five literal-unknown cells from Issue #15 comment 7847801642 were individually marked `REVIEWED_OPEN` with findings in `obligations.json`: QUO-001.R, QUO-004.R/T/W and QUO-005.R. The bounded review found no delete restore for persisted quote, no prior draft state for draft add/remove, and no source-visible inverse/complete transaction/spool behavior for print. These remain unresolved, not N/A.

## Evidence-field reconciliation

Added direct evidence that QUO-006 draft line removal recomputes quotation subtotal/discount/total values; this is a calculation applicability decision for an unsaved draft only.
