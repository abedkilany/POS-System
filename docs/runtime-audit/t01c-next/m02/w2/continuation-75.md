# M02-W2 continuation 75

**Prior head:** `68bed14aa4a7151eb163143c7b3eee5c1af295a8`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review only. No test, analyzer, build, application, or runtime execution. `SET-015.failure_atomicity` remains MISSING / NOT_RUN.

## SET-015.failure_atomicity candidate review

The saved candidate (`test/runtime_audit_t01c_m02_w2_negative_cash_replay_failure_test.dart:60-103`) rejects the `store_profile_v5` settings insert and compares the new cached negative-cash policy against the unchanged durable profile. It does not check sync events, pending sync rows, or AccountingService's configured policy.

The owner (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`) mutates `_storeProfile` and calls `AccountingService.configureMoneyPolicy` before staging the sync change and awaiting persistence. That accounting call immediately updates `CashBalancePolicyService` (`lib/core/services/accounting_service_inventory_setup.dart:27-35`). `_saveDirty` schedules profile and sync writes separately (`lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-479`). A profile-write failure therefore has relevant in-memory, accounting, and outbox effects whose postimages are not all covered by the candidate. This is a source-derived risk, not a claim about runtime result; the row remains open.
