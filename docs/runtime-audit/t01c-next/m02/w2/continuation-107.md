# M02-W2 continuation 107

**Prior head:** `0486d9829b6363d23aba203c3bf9907336495571`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** existing unrun retry candidate reviewed and source gap recorded; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-015.retry_idempotency` remains MISSING / NOT_RUN.

## SET-015 retry identity contract gap

Existing `AUD-T01C-M02-W2-SET-015-RI-01` invokes `updateStoreProfile` twice with the same target bool and directly observes two added durable `store_profile` update events whose payloads contain the same target policy (`test/runtime_audit_t01c_m02_w2_negative_cash_replay_failure_test.dart:12-57`). The public owner accepts only the full profile, configures the in-memory accounting policy, records an update change and saves (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). The outbox writer creates an event for each call (`lib/data/app_store_persistence_sync_core_outbox.dart:145-160`). There is no request/retry identity or dedupe key in this owner boundary.

The candidate characterizes repeated effects, but source does not define whether identical calls mean retry or intentional second save. Keep MISSING until a replay contract or stable request identity exists; no idempotency credit is inferred.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
