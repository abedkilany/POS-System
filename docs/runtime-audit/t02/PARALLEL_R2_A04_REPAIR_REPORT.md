# A04 Repair Progress — T02

## Scope and release

The A04 repair scope contains 36 R2 cases plus the R3 deltas `PUR-010.failure_atomicity` and `PUR-012.invalid_boundary`, for 38 cases total. F00 commit `9b8ad2da187f922a98e99cca9b8c5e2b4a145b99` was fast-forwarded into `audit/t02/repair-a04`. Its release and changed transaction/outbox helpers were reviewed statically. No blocking compatibility issue was found for the routes repaired below. The F00 helper owns the outer transaction; business writes, event/queue/sequence writes, and any operation receipt must be completed in that transaction. No nested outer transaction or pre-commit cache/observer publication is permitted.

All evidence remains `NOT_RUN`. No tests, analyzer, build, application, or Actions were run. `git diff --check` was used for whitespace validation only.

## Pushed work

- `2dbc3b3` — W28 rejects explicit NaN/infinite purchase-return refunds before receipt lookup or writes; a no-write witness was added.
- `da79e4b` — W03 draft expense and purchase deletes now reread authoritative rows inside F00 and commit tombstones with outbox events. Replay/failure witnesses cover rollback and one-event retry behavior.
- `d0305bf` — W09 checks current expense posting/payment state and refundable cap inside the refund transaction, with durable same-key receipt/fingerprint checks and a distinct-key cap witness. The service accepts stable keys, but the public caller path still uses a generated key in a central-owned file; W09 remains partial pending central coordination.
- `aa316ab` — W01 `returnPurchase` now performs authoritative re-read, stock/journal/supplier-ledger reversal, purchase update, and F00 outbox commit in one top-level transaction. The witness injects an outbox insert failure and checks rollback before successful retry.
- `7423dce` — W01 `createPurchaseReturn` now commits the return document, stock/accounting/compatibility ledger, purchase counter, and F00 outbox together. The witness injects outbox failure and checks rollback and retry.

Each commit was pushed to `origin/audit/t02/repair-a04` with `[skip ci]`. The latest verified remote head is `7423dcec5546d9c05b6504d6a31f93a22a94dfc2`.

## Remaining work and boundaries

The case-level CSV records every assigned case, its implementation state, and why it remains open. W01 is not complete. Several A04-owned callers depend on transaction/notification behavior exposed only by central-owned facades or files: expense posting/bulk posting/cancellation need a safe no-notify transaction API; purchase settlement needs central-owned `app_store_warehouse_cash_settlement.dart` coordination; stable W09 caller identity also needs that route or contract changed. The posted purchase-return edit pipeline currently owns a transaction, so it cannot be placed inside F00 without a transaction-aware pipeline contract. Other create/receipt/edit paths need their complete business and payment boundaries refactored before they can be called atomic.

W22 remains pending the permissions policy decision and is outside A04 ownership. No shared central files, Main, review branches, application code outside assigned ownership, or test behavior was changed beyond the listed A04-owned witnesses.
