# M02-W2 continuation 74

**Prior head:** `ed3378088415f97db69cffb7f858968d11438b95`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review only. No test, analyzer, build, application, or runtime execution. `SET-014.failure_atomicity` remains MISSING / NOT_RUN.

## SET-014.failure_atomicity candidate review

The saved candidate (`test/runtime_audit_t01c_m02_w2_negative_stock_replay_failure_test.dart:58-98`) rejects the `store_profile_v5` settings insert and compares the cached negative-stock policy with the unchanged durable profile JSON. It does not inspect the sync event or pending queue postimage.

`updateStoreProfile` mutates the profile and stages a sync change before `_saveDirty` (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). `_saveDirty` (`lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-479`) creates separate profile, sync-change, sync-queue, and sequence futures and awaits them together with `Future.wait`; no enclosing transaction is shown. Thus source review alone cannot predict whether those sync rows persist when profile persistence fails. This remains an incomplete negative failure witness; no execution or acceptance claim was made.
