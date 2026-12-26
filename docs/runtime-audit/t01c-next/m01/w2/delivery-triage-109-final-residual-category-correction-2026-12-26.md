# M01-W2 final residual category correction — 2026-12-26

This corrects the category grouping in triage #108 only: `ACC-019.sync` belongs under the `IMPLEMENTATION_DEFECT` proposal in #97 because the required fixed-asset depreciation schedule family is absent from the source snapshot mapping. It should not also appear in #108's `UNRESOLVED` group. The six `UNRESOLVED` keys are `CUS-007.retry_idempotency`, `CUS-007.concurrency`, `QUO-005.retry_idempotency`, `PUR-004.retry_idempotency`, `ACC-002.retry_idempotency`, and `ACC-014.reversal`.

This correction is a worker classification note only. The central ledger remains unchanged and the architect retains independent review/acceptance authority.
