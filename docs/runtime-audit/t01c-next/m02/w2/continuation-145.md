# M02-W2 continuation 145

**Prior head:** `ff16cbc4b85c41f37bfe0d2d09f23e1e9bd38959` (the architect CSV confirms this distinct row remains open).

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** strengthened an unrun profile failure postimage; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-004.failure_atomicity` remains PARTIAL / NOT_RUN.

## SET-004 injected profile persistence failure

This first note incorrectly described the in-memory cache and event as unchanged. The owner mutates `_storeProfile` and stages a StoreProfile SyncChange before awaiting persistence. The corrected failure postimage is recorded in continuation 147: cache and outbox contain the attempted profile while both durable profile rows remain at their preimages.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
