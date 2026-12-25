# M02-W2 continuation 87

**Prior head:** `57970667f296493e0b1bac42fb84bc0e066823d7`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review and structural checks only. No test, analyzer, build, application, or runtime execution. `SET-012.failure_atomicity` remains MISSING / NOT_RUN.

## SET-012.failure_atomicity outbox postimage

Strengthened `AUD-T01C-M02-W2-SET-012-FA-01` at `test/runtime_audit_t01c_m02_w2_print_settings_retry_test.dart:102-214`. After the injected `store_profile_v5` insert abort, the candidate expects one independently persisted `store_profile` update event, follows its in-memory event ID to the durable event, and asserts the exact attempted printer ID/copy count. It also reads the corresponding `pending_sync_changes` and `sync_queue` row counts and matches them to the event's persisted `is_synced` state. The durable profile preimage remains unchanged while the outbox event persists.

Source order applies the cache mutation and records the sync change before `_saveDirty` (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). In the SQLite hot path, profile, sync event, queue, and sync sequence writes are independent futures (`lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-479`); sync events and their pending row are transactionally persisted as a separate operation (`lib/core/storage/sqlite/sync_sqlite_store.dart:86-143`), and queue rows use their own transaction (`:153-180`). This candidate characterizes a profile/outbox split and not a passing atomicity outcome or rollback. No test was run.
