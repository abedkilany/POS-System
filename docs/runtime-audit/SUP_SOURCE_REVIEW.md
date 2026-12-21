# SUP source review notes (T01a)

Baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. Supplier operations were traced through supplier UI, shared account dialog, accounting domain and voucher persistence.

- **SUP-001/002 create/edit:** supplier service checks permission, blank name and duplicate normalized name; mutates supplier/index, records sync and awaits persistence. Invalid-boundary (create), cross-module, retry, concurrency, failure and sync are REQUIRED; calculation is N/A.
- **SUP-003 delete:** soft-deletes supplier, soft-deletes related active supplier prices, records sync changes and saves both domains. Invalid-boundary, cross-module, retry, concurrency, failure and sync are REQUIRED; calculation is N/A.
- **SUP-004 pay supplier on account:** supplier subledger opens the shared account-payment dialog; supplier route has no invoice allocations and requires reference or note. `settleAccountPayment` validates type/amount, requires supplier-payment permission and cash permission/context when cash, requires authoritative SQLite and calls `PaymentVoucherService.createPayment`. Voucher/payment/accounting and optional cash effects run within a SQLite transaction; account-transaction refresh and sync save follow.
- **SUP-005 balance/ledger:** uses accounting balance and shared ledger projection/deferred load. Invalid-boundary, calculation and cross-module are REQUIRED; other observer axes remain pending because the exact route's read/materialization behavior is not certified.
- **SUP-006 statement:** selects date range, filters accounting transactions and dispatches statement PDF to platform print. Invalid-boundary, calculation, cross-module, retry and concurrency are REQUIRED; failure/reversal/restart/sync remain open under source-boundary evidence.

All eight SUP unknown cells were individually reviewed against Issue #15 comment 7847797774 and marked `REVIEWED_OPEN` in `obligations.json`. Supplier create/edit has no exact same-ID inverse; ledger and statement observer/output boundaries remain incomplete. OD-004 applies.

## Residual observer evidence sweep

SUP-005 is a read-only supplier balance/ledger panel; retry/idempotency, concurrency, failure atomicity, restart and sync are N/A for the bounded query/display route. SUP-006 statement output has no business transaction to partially commit or sync. No report result was executed or accepted.

## Evidence-field reconciliation

Added direct supplier service evidence for SUP-002 required-name and duplicate-active-name edit boundaries.
