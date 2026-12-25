# M02-W2 continuation 147

**Prior head:** `84331214e9ff320357940b7afeba9a2cfa5253f6`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** corrected the SET-004 failure postimage and added exchange-rate concurrency assertions; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-004.failure_atomicity` and `SET-007.concurrency` remain PARTIAL / NOT_RUN.

## SET-004 failure witness correction

Correction to continuation 145: the owner assigns `_storeProfile` and records the StoreProfile SyncChange before `_saveDirty` (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-360`). Dirty persistence launches profile, sync-event, and queue writes as separate futures (`lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-473`). The witness now expects the attempted profile in cache and one in-memory change; durable profile settings/mirror remain the preimage, while one sync event and one pending queue row carry the attempted payload. After the injected failure is removed, a reload is expected to restore the durable preimage. This is a cache/profile/outbox split, not a passing atomicity result.

## SET-007 exchange-rate concurrency

The existing concurrent profile test now overlaps two complete snapshots with distinct USD→LBP rates and invoice currencies, then requires cache and direct SQLite profile to equal either complete A or B tuple. A hybrid rate/currency projection fails the candidate. This remains PARTIAL / NOT_RUN pending review.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
