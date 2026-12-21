# CSH source review notes (T01a)

Baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. Cash drawer, deposit/withdrawal/transfer, reversal and view/print paths were traced to data owner.

- **CSH-001/002 drawer open/close:** SQLite drawer service checks permission/location/open-session state, rounds opening/count values, computes expected cash and reconciliation variance, and can create linked funding/reconciliation movements in a transaction. Invalid-boundary, calculation and cross-module applicability are REQUIRED; sync/reversal remain under separate source review.
- **CSH-003/004 deposit/withdrawal:** Cash UI dispatches a typed amount/location/counterpart operation to accounting/cash service; values change cash location and counterpart ledger state. Invalid-boundary and calculation are REQUIRED; deposit cross-module is REQUIRED.
- **CSH-005 transfer:** source/destination cash locations and amount flow through cash transfer/accounting services, affecting both locations and ledger; invalid-boundary, calculation and cross-module are REQUIRED.
- **CSH-006 direct cash expense:** service branch exists in `_cashOperationDialog` switch, but inspected Cash menu exposes deposit/withdrawal and vault/shift transfer, not a separate direct-expense item. Its existence as an independent indexed UI action remains a scope question; no N/A is inferred.
- **CSH-007 reversal:** history action confirms, calls `CashReversalService.reverseReference`, refreshes accounting from SQLite and reloads. Calculation and cross-module applicability are REQUIRED; other pending fields remain under review.
- **CSH-008–012:** read/summary/report/print paths read cash ledger or voucher state. `_CashHistorySnapshot._load` calls `PaymentVoucherService.backfillLegacyCashLedger()` before querying rows, so these page observers cannot be called immutable from their query alone. Summary/report calculation and service boundaries are recorded per row; print actions cross PDF/platform output.

All 11 CSH unknown cells were individually re-reviewed against Issue #15 comment 7847797774 and marked `REVIEWED_OPEN` in `obligations.json`. CSH-008–012 share uncertainty about compatibility materialization, no same-ID inverse, and/or external print output. CSH-006's independent UI status is recorded for later owner decision.

## Residual sync and report evidence sweep

Cash drawer/deposit/withdrawal/transfer/reversal routes affect cash drawer/location or ledger records included in `unified_snapshot.dart#L145-L160`; sync applicability is REQUIRED for CSH-001–007. CSH-008 history load invokes idempotent legacy voucher-to-ledger materialization before querying and therefore also has a sync write boundary. CSH-009 current cash summary is read-only; retry/concurrency/failure/restart/sync are N/A for this view. CSH-008–012 invalid/empty/session/output boundaries are REQUIRED; CSH-010–012 bounded report/receipt output has no business transaction to retry or sync. CSH-006's independent UI-menu scope remains open under OD-006.

## Evidence-field reconciliation

Added service-level evidence for CSH-004 physical cash/journal persistence, cross-module accounting interaction, transaction/concurrency boundary and applicable failure atomicity. These are required review dimensions; no transaction success is claimed.
