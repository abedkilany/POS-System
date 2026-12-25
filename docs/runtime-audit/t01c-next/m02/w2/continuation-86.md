# M02-W2 continuation 86

**Prior head:** `df8eabcd3b2a7b53cf1e8c653fafa5e2767048ec`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review and structural checks only. No test, analyzer, build, application, or runtime execution. `SEC-006.failure_atomicity` remains MISSING / NOT_RUN.

## SEC-006.failure_atomicity negative postimage

Strengthened the existing `AUD-T01C-M02-W2-SEC-006-FA-01` candidate at `test/runtime_audit_w16_security_accounts_test.dart:560-619`. It captures the target user's pending in-memory sync-intent count before the injected `app_users` soft-delete failure, then asserts exactly one new staged `user/delete` SyncChange, the user absent from AppStore cache, the durable SQLite user still active, and zero durable `pending_sync_changes` delete rows.

The owner removes the cached user and stages the delete intent before `_saveRolesAndUsers` (`lib/data/app_store_identity_users.dart:631-639`); `_recordSyncChange` inserts the intent into the in-memory change list (`lib/data/app_store_persistence_sync_core_outbox.dart:145-160`), exposed by `store.sync.pendingChanges` through `lib/data/app_store_core_loading_projections.dart:318-337`. The later database failure prevents the follow-up sync-state persistence call. This more completely characterizes cache/outbox divergence but is not a passing failure-atomicity result or rollback claim; keep the row MISSING until an approved failure outcome or compensation behavior is proven.
