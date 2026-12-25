# M02-W2 continuation 114

**Prior head:** `459534a4235429042604df129055f23e68376158`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** existing unrun replay candidate reviewed and source gap recorded; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-014.retry_idempotency` remains MISSING / NOT_RUN.

## SET-014 negative-stock replay identity gap

The existing `AUD-T01C-M02-W2-SET-014-RI-01` calls `updateStoreProfile` twice with the same target negative-stock policy and observes two additional durable `store_profile` update events with the same payload (`test/runtime_audit_t01c_m02_w2_negative_stock_replay_failure_test.dart:12-56`). The owner processes a full profile and records an update on each call (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`); the outbox persists a separate event per invocation (`lib/data/app_store_persistence_sync_core_outbox.dart:145-160`). There is no retry/request ID or dedupe branch to distinguish replay from an intentional second save.

This is a duplicate-effect characterization, not idempotency evidence. Keep MISSING until an approved replay contract or stable request identity exists; witness remains NOT_RUN.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
