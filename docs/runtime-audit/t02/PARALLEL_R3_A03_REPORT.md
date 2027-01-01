# A03 — T02 Round 3 focused review

## Scope and source authority

Reviewed exactly the 26 A03 rows in `PARALLEL_R3_ASSIGNMENTS.csv` pinned at central commit `6f3c8c051bda6009064dfb4dcb96a6621bf695bd`. Every row had R2 status `REVIEWED_INCONCLUSIVE_NOT_RUN`. The 41 reassigned rows and all other owners’ rows were excluded.

The branch began at pinned R2 head `d77d0bfa384ed2c36d7231f9ce6846a6b096b2cb`. Protocol and assignments were read from the requested central commit, and the full R2 central quality gate was read there. No central branch was merged or edited. All source and test references recorded here were checked against the immutable production/test tree `3c35b69e9b701540b6454530f9715f19e36290f5`; every cited file exists and every cited line range is within that file. The working branch has no `lib/` or `test/` changes relative to that tree.

Review was static. No Tests, Analyzer, Build, app, Actions, or runtime validation were run. Every evidence row is `NOT_RUN`. No application, test, Main, assignment, R1/R2 evidence, or central register file was changed.

## Dispositions

- Assigned: **26**; substantively reviewed: **26**; pending: **0**.
- `REVIEWED_VALID_NOT_RUN`: **18**.
- `REVIEWED_DEFECT_NOT_RUN`: **1**.
- `REVIEWED_INCONCLUSIVE_NOT_RUN`: **7**.
- Duplicate IDs: **0**; foreign IDs: **0**; all R2 statuses copied from the pinned assignment.

All 26 cases moved from R2 inconclusive: 18 to valid, 1 to defect, and 7 remain inconclusive. The evidence CSV explains each axis separately and includes its exact source/witness route.

## Defect

**R3-A03-D001 — sequential replay of customer deletion emits a second durable sync event.** `deleteCustomer(id)` continues through an already tombstoned indexed customer, assigns a fresh `deletedAt`, records another `customer/delete` sync change, and schedules another audit record. The same-ID replay witness directly reads one tombstone row but two durable delete events. This is a production retry-idempotency defect for `CUS-003.retry_idempotency`; no remote delivery behavior is claimed. Concurrent same-ID deletion is a distinct case and its witness observes one event (`CUS-003.concurrency`).

## Resolved gaps

- `AUX-030.cross_module`: traced the Direct supplier UI through commerce, local committed sync change, diagnostics, trace display and clipboard projection. Concurrent mounted editors select their own event IDs. Scope ends at the local UI/diagnostics boundary.
- `AUX-068.reversal`: verified the owner-authorized recovery contract. Backfill is a guarded additive snapshot recovery inside one transaction; repeated heavy load preserves exact snapshot and posted stock/journal/audit preimages. No general inverse migration is claimed.
- `AUX-078.concurrency` and `.restart`: current witnesses now cover an older refresh response arriving after a newer cache result and a file-backed SQLite close/reopen with refreshed entitlement/token hydration.
- `CUS-003.concurrency`, `.cross_module`, `.sync`: current owner-route and overlapping witnesses assert durable tombstone/event cardinality, event payload, active lookup removal and walk-in fallback.
- `DLV-004.retry_idempotency`: mounted delivery-note printing uses request identity/fingerprint/receipt; witness covers in-flight suppression, known refusal, unknown outcome and explicit fresh reprint. Physical printer completion remains outside its guarantee.
- `QUO-004.concurrency` remains inconclusive: central T01 points to line 193 in a file ending at line 192; the verified existing print witness dispatches once and has no concurrent oracle. `.retry_idempotency` remains inconclusive because quotation printing calls the non-receipt `printReport` path and repeated output may be a deliberate additional copy.
- Sale cancellation/return and return-cancellation physical/restart axes remain inconclusive where witnesses omit separately written document, account-ledger or sync-queue rows. In particular, the central R2 gate identifies the post-commit outbox risk; stock/journal assertions alone do not prove complete durable state.
- `CUS-002.retry_idempotency` remains inconclusive: the API has no stable request identity and the same-field edit can be either an intentional second edit or a replay, while the witness observes two update events.

## Repository state

The only intended changed paths are `docs/runtime-audit/t02/PARALLEL_R3_A03_EVIDENCE.csv` and this report. R1/R2 evidence and reports, Main, and the central register remain unchanged. This is an architect’s static disposition only, not central acceptance or T02/T03 closure. Commits for this round carry `[skip ci]`.
