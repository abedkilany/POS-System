# EXP source review notes (T01a)

Baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. Applicability classifications are based on source boundaries; none is a runtime pass.

- **EXP-001/002 create/edit draft:** `app_store_catalog_parties_expenses_expense_posting.dart#L400-L478` validates title/category/positive finite amount and posted/cancelled state, then records expense create/update sync state. Amount and expense/accounting boundaries apply.
- **EXP-003 delete draft:** `#L616-L650` soft-deletes a draft, refuses posted/cancelled cases, emits a delete sync event and saves persistent state. No amount calculation or posted financial effect occurs.
- **EXP-004 post expense:** `#L479-L530` requires an eligible draft, delegates cash or credit accounting before exposing Posted state, then records a post sync event. `accounting_service_expenses.dart#L19-L72` commits journal/cash operation/ledger/location effects transactionally.
- **EXP-005 bulk create/post:** `#L532-L615` validates all inputs and prepares previews before `recordExpensesBulk`; it publishes/syncs state only after the accounting batch succeeds.
- **EXP-006 edit posted expense:** `#L4-L170` uses an authoritative SQLite transaction and posted-document pipeline, checks version and downstream settlement/refund dependencies, reverses existing cash effects and reposts revised values.
- **EXP-007 cancel posted expense:** `#L650-L740` requires posted state, reverses cash/accounting reference, updates status and records a cancel sync event.
- **EXP-008 settle outstanding credit expense:** `cash_page_methods_02.dart#L292-L520` filters posted credit expenses by outstanding liability, validates positive payment up to payable and open drawer/session, then posts a cash withdrawal using an expense-specific idempotency key.
- **EXP-009 refund expense cash:** `app_store_warehouse_cash_settlement.dart#L20-L58` checks posted state and available overpayment, then delegates to PaymentVoucherService. Invalid-boundary, cross-domain, persistent-write/retry, reversal and sync applicability apply.

All 13 EXP literal unknowns were individually re-reviewed and remain `REVIEWED_OPEN`: seven reversal boundary cells and two output cells plus the remaining catalog/create/edit unknowns as enumerated in `obligations.json`. Print source cannot establish physical output; separate update/delete/cancel routes do not by themselves prove exact same-ID inverse behavior.

## EXP-010–018 output and expense catalog

- **EXP-010 statement print / EXP-011 individual print:** `expenses_page_split_01.dart#L270-L300` and `#L747-L770` route to account-statement or expense PDF generation and PrintService. Date/data boundary, monetary formatting and PDF/OS handoff apply. Repeated/overlapping external print requests apply; business atomicity, reversal, restart and sync are N/A. EXP-010.W and EXP-011.W remain OPEN because physical output completion is external.
- **EXP-012 parent catalog; EXP-013–018 category/type create/edit/delete/archive:** `expenses_page_split_03.dart#L392-L520` protects used catalog entries by archive, checks duplicate active names and routes categories/types to local preference persistence at `#L177-L218`. No monetary calculation occurs. Catalog values feed expense entry/report paths. Retry/concurrency/failure and restart applicability apply to preference persistence; no business sync event is emitted. Reversal cells remain OPEN/PENDING under OD-010 where the exact same-ID inverse boundary is not established.

## Evidence-field reconciliation

Added per-axis direct evidence for EXP-002 edit validation, EXP-007 cancel persistence/accounting/sync boundary, EXP-008 credit settlement store/cross-module/concurrency/failure boundary, EXP-009 refund authorization and amount entitlement, EXP-010 statement calculation, and EXP-013/014/016/017 expense-catalog validation. No financial result or runtime success is claimed.
