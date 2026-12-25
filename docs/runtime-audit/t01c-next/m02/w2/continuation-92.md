# M02-W2 continuation 92

**Prior head:** `da8ffb54b1f4a583e90f4425c1546d1b2968c1f1`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review and structural checks only. No test, analyzer, build, application, or runtime execution. `SET-014.failure_atomicity` remains MISSING / NOT_RUN.

## SET-014.failure_atomicity outbox postimage

Strengthened `AUD-T01C-M02-W2-SET-014-FA-01` at `test/runtime_audit_t01c_m02_w2_negative_stock_replay_failure_test.dart:58-142`. In addition to the attempted in-memory policy and unchanged durable profile, it now expects exactly one independently persisted store_profile update, resolves the new event by its in-memory ID, checks `allowNegativeStock` in the event payload, and reads event-linked `pending_sync_changes` and `sync_queue` row counts against `is_synced`.

The profile owner stages the sync change and schedules profile/outbox writes before awaiting them (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357; lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-479`). The event and its pending row use their own transaction (`lib/core/storage/sqlite/sync_sqlite_store.dart:86-143`); the queue has a separate transaction (`:153-180`). This is a complete local profile/outbox failure split, not an approved atomicity outcome or rollback claim. No test was run.
