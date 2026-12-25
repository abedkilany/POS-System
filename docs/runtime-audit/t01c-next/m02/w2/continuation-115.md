# M02-W2 continuation 115

**Prior head:** `d5269b0f8564fe64744e1d42b2ed99d249d258e1`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review and structural checks only. No test, analyzer, build, application, or runtime execution. `SET-015.failure_atomicity` remains MISSING / NOT_RUN.

## SET-015 failure stage and unobserved outbox postimage

The candidate injects failure at the `store_profile_v5` settings insert and observes AppStore plus AccountingService policy changed while the durable profile remains at its preimage (`test/runtime_audit_t01c_m02_w2_negative_cash_replay_failure_test.dart:61-107`). The owner configures the accounting policy and records the profile sync event before awaiting dirty persistence (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`).

The SQLite hot path assembles independent writes, clears `_sqliteDirtySyncChanges` and `_sqliteDirtySyncQueue` before awaiting their event/queue/sequence persistence, and then awaits `Future.wait`; these writes are not enclosed in one shared transaction (`lib/data/app_store_persistence_sync_core_dirty_writes.dart:364-475`). The candidate does not inspect event/queue postimages, in-memory dirty-state recovery, or retry behavior. Therefore the precise failure outcome across the profile and outbox remains uncertified. Keep MISSING pending complete postimage and an approved rollback/compensation contract.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
