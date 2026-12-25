# M02-W2 continuation 145

**Prior head:** `ff16cbc4b85c41f37bfe0d2d09f23e1e9bd38959` (the architect CSV confirms this distinct row remains open).

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** strengthened an unrun profile failure postimage; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-004.failure_atomicity` remains PARTIAL / NOT_RUN.

## SET-004 injected profile persistence failure

The shared Settings profile candidate already injects a rejection of the `store_profile_v5` settings insert and checks unchanged AppStore profile fields plus no in-memory StoreProfile sync change. It now also directly snapshots and compares both `settings.store_profile_v5` and `local_key_values.store_profile_v5`, and checks the durable store-profile event count is unchanged (`test/runtime_audit_w14_store_currency_test.dart:983-1060`). This gives a durable no-write postimage for the legal profile edit fixture; it does not claim behavior for every individual profile section without independent review.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
