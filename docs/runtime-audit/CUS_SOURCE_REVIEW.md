# CUS source review notes (T01a)

Baseline: `02b8cef554d2caf26b485b6813e366963d97ee49`. Customer operations were traced through customer UI, shared ledger/payment dialogs, accounting and voucher persistence. This is applicability review only, not behavior verification.

- **CUS-001/002 customer create/edit:** the UI saves through `addOrUpdateCustomer`; the data owner checks permission, blank name and duplicate normalized active names, updates customer/index state, records sync and awaits persistence. Invalid-boundary (create), cross-module, retry, concurrency, failure and sync are REQUIRED; calculation is N/A.
- **CUS-003 delete:** UI confirmation calls a soft-delete service; missing IDs are a no-op and walk-in identity is protected. Invalid-boundary, cross-module, retry, concurrency, failure and sync are REQUIRED; calculation is N/A.
- **CUS-004 unallocated receipt:** account mode passes no invoice allocations to `settleAccountPayment`. The voucher service stores the receipt, amount as unallocated credit, accounting posting and cash movement when applicable inside SQLite transaction; sync/cache refresh follows.
- **CUS-005 allocated receipt:** invoice mode selects open sales, converts due amounts between voucher and invoice currencies, caps allocations to due, rejects amount over selected balances and passes allocations through the same receipt service. The operation remains distinct from CUS-004 and SAL-009 route semantics.
- **CUS-006 balance/ledger view:** customer balance and shared ledger projection depend on accounting rows and deferred data loading. Invalid-boundary, calculation and cross-module are REQUIRED; retry/concurrency/failure/reversal/restart/sync remain PENDING because the exact observer call chain includes possible compatibility materialization and was not certified as immutable.
- **CUS-007 statement:** date range and account identity select accounting transactions for a statement PDF and platform printing. Invalid-boundary, calculation, cross-module, retry and concurrency are REQUIRED; failure/reversal/restart/sync remain open due the bounded observer and platform-output evidence gaps.
- **CUS-008 unpaid accounts:** customer pages are read from SQLite where available, accounting balances are computed, positive balances are sorted, and a receivables PDF is printed. Calculation, cross-module, retry and concurrency are REQUIRED. Other source-insufficient observer/output axes remain pending.

All 11 CUS literal-unknown cells were individually reviewed against Issue #15 comment 7847797774 and marked `REVIEWED_OPEN` in `obligations.json`. Customer create/edit/delete has no exact same-ID restore; ledger/statement/receivables observer chains do not establish a complete no-write boundary or platform print behavior. OD-004 applies; no cell was converted from unknown by absence alone.

## Residual observer evidence sweep

CUS-006 and SUP-005 are read-only balance/ledger panels; retry/idempotency, concurrency, failure atomicity, restart persistence and sync are N/A for the bounded query/display route. CUS-007, CUS-008 and SUP-006 statement/print output has no business transaction to partially commit or sync. CUS-008 empty-ledger and output boundary is REQUIRED. This does not assert report arithmetic or printer completion.

## Evidence-field reconciliation

Added direct service evidence for CUS-002 name/duplicate edit validation and the CUS-008 receivables report balance/filter/sort/total calculation.
