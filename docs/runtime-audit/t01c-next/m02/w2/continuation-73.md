# M02-W2 continuation 73

**Prior head:** `1662455175c378603716e3b2a9a896d8cfb66af0`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review only. No test, analyzer, build, application, or runtime execution. `SET-014.retry_idempotency` remains MISSING / NOT_RUN.

## SET-014.retry_idempotency candidate review

The saved candidate (`test/runtime_audit_t01c_m02_w2_negative_stock_replay_failure_test.dart:12-56`) calls `updateStoreProfile` twice with the same `allowNegativeStock` value and directly checks the durable profile plus the two newest `store_profile` event payloads. It observes one durable update event for each call with the same policy value.

The owner (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`) records a new update on each invocation and has no replay identity or dedupe branch. The correct final setting does not make the repeated sync effects idempotent. This is negative characterization only, so the row remains MISSING / NOT_RUN; no candidate was executed or accepted.
