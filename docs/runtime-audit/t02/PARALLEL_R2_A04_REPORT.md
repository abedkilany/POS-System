# A04 — T02 Round 2 independent static audit

## Scope and result

- Repository: `abedkilany/POS-System` (Ventio Old).
- Branch: `audit/t02/parallel-r1-a04`.
- R2 starting head: `d6cd3f0f170e03167184e291415d11fc5ddedcb7` (A04 R1 evidence/report commit).
- Production tree reviewed: common base `3c35b69e9b701540b6454530f9715f19e36290f5`.
- Central quality gate read in place from `audit/t02/review-wave01` at `49ad3b46c20b659bcf357caa7e3c21192c3bab56`; it was not merged or edited.
- Assigned and re-reviewed: 459/459 requirements across the A04 assignment list; unreviewed: 0.
- R1 judgments retained in the `r1_status` column and in the untouched R1 evidence/report.
- R2 results: 386 `REVIEWED_VALID_NOT_RUN`, 36 `REVIEWED_DEFECT_NOT_RUN`, 37 `REVIEWED_INCONCLUSIVE_NOT_RUN`.
- All 459 execution fields are `NOT_RUN`. These are static technical judgments, not runtime passes.

## Defects established

Six distinct defect roots are recorded in the evidence CSV. Each defect ID is reused for all affected rows in its root; affected requirement IDs are listed below.

- **R2-A04-D001 — EXP-003 draft expense delete failure atomicity:** `deleteDraftExpense` changes the in-memory expense and stages sync/outbox state before awaiting `_saveDirty`. Dirty business and sync buffers are cleared and persisted through independent writes, with no joint transaction or restoration on failure. The W05 failure witness expects absence of a sync event, which conflicts with the pre-save in-memory publication path.
- **R2-A04-D002 — EXP-003 concurrency and retry idempotency:** overlapping/retried deletes do not serialize or recheck an authoritative persisted version and produce newly identified sync envelopes. The cited witness checks the tombstone but not event cardinality or retry identity. A duplicate durable sync effect is not ruled out.
- **R2-A04-D003 — post-commit business/outbox split:** `EXP-004.failure_atomicity`, `EXP-004.sync`, `EXP-005.failure_atomicity`, `EXP-005.sync`, `EXP-006.failure_atomicity`, `EXP-006.sync`, `EXP-007.failure_atomicity`, `EXP-007.sync`, `PUR-001.failure_atomicity`, `PUR-001.sync`, `PUR-002.failure_atomicity`, `PUR-002.sync`, `PUR-003.sync`, `PUR-004.failure_atomicity`, `PUR-004.sync`, `PUR-005.failure_atomicity`, `PUR-005.sync`, `PUR-006.failure_atomicity`, `PUR-006.sync`, `PUR-007.failure_atomicity`, `PUR-007.sync`, `PUR-008.failure_atomicity`, `PUR-008.sync`, `PUR-009.failure_atomicity`, `PUR-009.sync`, `PUR-010.sync`, `PUR-020.failure_atomicity`, and `PUR-020.sync`. These routes commit their main SQLite document/ledger/stock mutation, then stage sync and call a separate `_saveDirty(sync: true)`. `_recordSyncChange` stages in memory; `_saveDirty` clears dirty buffers and starts independent persistence writes. If the later outbox write fails, a caller can receive failure after the purchase/expense, accounting, cash, or stock effects are durable, without a matching durable event or a joint rollback/replay receipt. Normal-path sync witnesses do not cover this post-commit failure edge. Per-row production locations and operation scope are in the CSV.
- **R2-A04-D004 — EXP-009 refund cap race/replay:** the available refund amount is calculated before the transaction in `payment_voucher_service_methods_04.dart:266-393` and is not rechecked inside it. The AppStore wrapper creates a fresh timestamp key per invocation. Two distinct-key concurrent/retry requests can both consume the same overpayment cap. The main accounting/cash mutation is transactional; the defect is the stale pre-transaction cap and missing stable request identity.
- **R2-A04-D005 — PUR-003 draft purchase delete failure atomicity:** `deleteDraftPurchase` pre-mutates cached purchase and sync state before `_saveDirty`; those business/outbox writes do not share a rollback boundary. Its referenced failure test is cancellation, not deletion, so the production source is the basis of this finding.
- **R2-A04-D006 — PUR-003 concurrency/retry idempotency:** overlapping/repeated draft purchase deletes have no per-ID serialization, durable intent key, or authoritative persisted-state check and may stage multiple sync envelopes for one tombstone. The W02 witness checks the tombstone, not sync event cardinality.

For D003, the common split is visible in `lib/data/app_store_persistence_sync_core_outbox.dart:303-337` and `lib/data/app_store_persistence_sync_core_dirty_writes.dart:391-398,425,463-479`; the operation-specific callers are recorded row by row. The `EXP-005` and `EXP-006` witness rows do not claim their normal-path witnesses injected the later outbox failure. `PUR-010.failure_atomicity` remains inconclusive because the referenced injected failure covers cancellation, not the return operation.

## R1-to-R2 judgment reconciliation

The CSV preserves each exact R1 status and the new R2 status for all 459 rows. There are 71 changed judgments:

- 34 valid → defect: three EXP-003 findings, the repeated post-commit outbox issue across expense/purchase routes, and the EXP-009 refund race.
- 20 valid → inconclusive: selector identity or boundary gaps were found during rechecking; the listed witness did not establish the exact requested route/condition.
- 15 inconclusive → valid: a source/witness pair was traced sufficiently to support the specified static condition, including purchase race/restart selectors and report routes.
- 2 inconclusive → defect: `EXP-005.failure_atomicity` and `EXP-006.failure_atomicity`, after tracing the same post-commit outbox boundary as D003.

All 71 changed rows include a row-specific explanation in `independent_review`. Status arithmetic is consistent with R1: 425 valid, 0 defect, 34 inconclusive. R2 is 386 valid, 36 defect, 37 inconclusive.

The full `EXP-003` group was revisited across all ten assigned axes: normal, invalid boundary, permission, physical reads/writes, restart, concurrency, retry/idempotency, failure atomicity, reversal, and sync. Exact row-level selectors and scope are in the CSV. `AUX-017.permissions` now cites the actual maintenance report button/action permission checks and the viewer-denial witness (`maintenance_page_split_02.dart:822-827,438-455`; test lines `59-82`); the unrelated R1 source line was corrected. The five stale EXP-003 posting locators identified by the gate were replaced with current operation locations.

## Unresolved cases

These 37 remain `REVIEWED_INCONCLUSIVE_NOT_RUN` because the cited selector does not establish the requested route, inverse, permissions, failure, or restart behavior, or a current route mapping remains unresolved:

`AUX-050.restart`; `EXP-005.reversal`; `EXP-008.invalid_boundary`; `EXP-013.restart`; `EXP-014.cross_module`; `EXP-014.permissions`; `EXP-014.restart`; `EXP-014.retry_idempotency`; `EXP-015.failure_atomicity`; `EXP-015.retry_idempotency`; `EXP-016.restart`; `EXP-017.restart`; `EXP-017.retry_idempotency`; `PUR-002.permissions`; `PUR-003.permissions`; `PUR-005.permissions`; `PUR-006.permissions`; `PUR-007.permissions`; `PUR-008.invalid_boundary`; `PUR-008.permissions`; `PUR-009.permissions`; `PUR-010.failure_atomicity`; `PUR-010.permissions`; `PUR-011.reversal`; `PUR-012.failure_atomicity`; `PUR-012.invalid_boundary`; `PUR-012.permissions`; `PUR-014.invalid_boundary`; `PUR-016.permissions`; `PUR-016.restart`; `PUR-016.reversal`; `PUR-017.permissions`; `PUR-017.reversal`; `PUR-019.invalid_boundary`; `PUR-020.reversal`; `RPT-018.invalid_boundary`; `RPT-018.permissions`.

Each inconclusive row states its specific evidence limitation. None is silently carried forward as valid.

## Reconciliation, restrictions, and limits

- The 459 evidence IDs match A04 assignments one-to-one, in assignment order. R1 status values match the preserved R1 evidence. Duplicate, missing, extra, or non-owned IDs: 0.
- Explicit production/witness/defect source locators were checked for file existence and in-file line bounds; no locator errors were found. No CSV status or execution cell is blank.
- No workers were used. Luna 6 High was not selectable in the available model/runtime controls; the audit was performed with the active model.
- No tests, analyzer, build, application, Actions, or runtime validation were run. No application/test/workflow/Main/central-register files were edited, and the central branch was not merged. R1 files remain unchanged.
- Review time was approximately 45 minutes at finalization; the full assigned scope and evidence reconciliation were complete. Source review was shared across related rows, so per-row throughput is not an independent effort measure.
- Results are a static audit of the recorded source and authored witnesses. Witnesses were inspected but not executed. Central review still needs to reconcile findings with other architects and decide final T02 disposition.
