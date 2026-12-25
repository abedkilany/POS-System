# M02-W2 continuation 111

**Prior head:** `429c85b10ba55db0b044959f5279218931683441`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** behavioral witness strengthened and source-reviewed; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-015.concurrency` remains PARTIAL / NOT_RUN.

## SET-015 overlapping profile writes

The W15 case now counts profile update events before two overlapping `updateStoreProfile` calls with false and true policy values. It then asserts exactly two new events, verifies their durable payloads contain both requested values, reloads, and compares the final in-memory profile and AccountingService policy with the independent durable `store_profile_v5` row (`test/runtime_audit_w15_device_policy_test.dart:249-284`). The owner updates profile state and records a sync event before awaiting dirty persistence (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`; dirty writer `lib/data/app_store_persistence_sync_core_dirty_writes.dart:4-30`).

This checks both intent envelopes and coherent final postimage. The code does not specify which overlapping update must win, so the witness does not assert a linearization rule. Keep PARTIAL / NOT_RUN pending independent review and owner-defined ordering semantics.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully; candidate recorded without acceptance.
