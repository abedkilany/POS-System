# A04 — T02 Round 3 static resolution

## Scope and outcome

- Repository: `abedkilany/POS-System` (Ventio Old).
- Branch: `audit/t02/parallel-r1-a04`.
- R3 starting head: `04338733da4b07e7230676c7c3401331222969e4`.
- Central R3 protocol, assignment list, and requested R2 central quality gate were read at `audit/t02/review-wave01` commit `6f3c8c051bda6009064dfb4dcb96a6621bf695bd`. The central branch was not merged or edited. Production/test source review followed the immutable tree named by the R3 protocol, `3c35b69e9b701540b6454530f9715f19e36290f5`.
- Assigned: 37/37. Substantively reviewed: 37. Pending: 0.
- R3 dispositions: 35 `REVIEWED_VALID_NOT_RUN`, 2 `REVIEWED_DEFECT_NOT_RUN`, 0 `REVIEWED_INCONCLUSIVE_NOT_RUN`.
- All 37 execution fields are `NOT_RUN`. These are static source and authored-witness judgments; no runtime result is claimed.

The CSV retains the exact R2 owner and status for each assigned requirement. Every former R2 inconclusive judgment is reconciled row by row: an exact current witness and/or traced source boundary resolved 35 rows; two concrete production defects are recorded below. The full row-level scope, evidence and reason for each disposition are in [PARALLEL_R3_A04_EVIDENCE.csv](PARALLEL_R3_A04_EVIDENCE.csv).

## Defects

- **R2-A04-D003 — postcommit sync/outbox split; `PUR-010.failure_atomicity`.** `returnPurchase` commits purchase status, inventory/FIFO changes, journal reversal and supplier compatibility ledger inside one SQLite transaction. It then changes cache state, stages a sync change and separately flushes sync with `_saveDirty(sync: true)`. A failure in that later flush can be returned after the business transaction committed, without a joint rollback or durable replay receipt for this return route. The normal full-return/replay witness does not inject a postcommit outbox failure. This reuses the existing R2 root, which already includes `PUR-010.sync`; it does not assert that the whole purchase reversal transaction is unprotected.
- **R3-A04-D001 — non-finite refund amount accepted as full entitlement; `PUR-012.invalid_boundary`.** `refundPurchaseReturnCash` maps both `null` and any non-finite requested amount to the full refundable entitlement. Its fingerprint also maps non-finite input to `null`, so NaN/Infinity is indistinguishable from an omitted amount for the same idempotency key. This is a concrete money-moving boundary where malformed input can become a full supplier cash refund. The exact cited normal refund test covers finite values, not this input.

## Transaction and replay distinctions

- `PUR-010.failure_atomicity` was separated into its guarded core mutation and later outbox flush. Core SQLite purchase/stock/accounting writes are transaction-protected; sync persistence is a subsequent write, leaving the postcommit failure edge described above.
- `PUR-012.failure_atomicity` concerns a different path: `refundPurchaseReturnCash` writes the balanced journal, cash ledger, compatibility account row, drawer balance, and durable idempotency receipt in one SQLite transaction, rechecking the receipt and entitlement inside it. The AppStore refreshes memory after that service transaction. Existing same-key race and receipt-retry witnesses support one durable intent and cache repair. There is no dedicated injected SQL failure witness for this exact route, so this disposition relies on the full static transaction boundary plus those race/replay witnesses; no runtime fault-injection claim is made.
- Ordinary `refundPurchaseCash` overpayment/refund reversal (`PUR-011.reversal`) was audited separately from purchase-return cash refunds. Its exact witness verifies refund replay cardinality, reversal, drawer balance restoration and restored entitlement.
- Expense settlement `EXP-008.invalid_boundary` is supported by the exact over-cap witness: a $10.01 settlement against $10 outstanding is rejected while drawer and payable balances remain unchanged. The witness does not establish the separate missing/closed-shift boundary.
- Purchase permissions, draft edits, local unsaved cart line actions, posted purchase edits, empty-source boundaries and reports are each scoped to their actual API or UI route in the evidence CSV. In particular, `PUR-017` is a local unsaved cart-line action, not a persisted line-delete API; `PUR-020` is reversal and replacement of posted purchase journals, not restoration of an unposted draft.

## Reconciliation and verification

- The 37 evidence IDs match A04 assignments exactly, one-to-one and in assignment order; duplicate, missing, extra and foreign IDs: 0.
- Exact R2 owner and status values match the pinned assignment CSV for all rows.
- Defect roots: 2. Affected assigned rows: `PUR-010.failure_atomicity` (existing R2 root `R2-A04-D003`) and `PUR-012.invalid_boundary` (new root `R3-A04-D001`).
- All evidence rows have non-empty source, witness, scope and disposition fields, and every execution value is `NOT_RUN`. File paths and relevant line ranges were checked against the checked-out source tree. `git diff --check` passed; this is a whitespace check only, not a test or analyzer run.
- R1 and R2 evidence/report files were not edited. No central register, assignment, Main, application, test, workflow or other project file was changed. Only the two R3 A04 deliverables were edited.
- No workers were used. Luna 6 High was not selectable through the available model/runtime controls; the active model performed the review.
- Review was completed early once all 37 assigned cases had substantive source/witness review, as allowed by the protocol. The first recorded R3 checkpoint was at 22:39:48 +02:00 and evidence completion at 22:48:03 +02:00 (about 9 minutes between recorded checkpoints); time before the first checkpoint was not recorded, so this is not a total hands-on duration measurement.
- No Tests, Analyzer, Build, application, Actions, or runtime validation were run. No T02 closure or central acceptance is claimed. The central reviewer still needs to reconcile these findings with the full audit batch.

## Checkpoint commits

All commits include `[skip ci]`; remote head was verified after each push.

- `be1bfd93a72b8e52d699655f56d74ec2d9c5be55` — checkpoint 13.
- `4496284214ee1a1f7341724798918005ae3ac095` — checkpoint 23.
- `e618503d6fa4738ddc09eebd6be2dea6c4d1f9be` — all 37 evidence rows.
