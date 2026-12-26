# M03 W1 production round 48 — SYS-028 manual backup replay gap

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No test, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: `SYS-028.retry_idempotency` remains `MISSING / UNRESOLVED`; no acceptance or status change is claimed.

## Evidence and gap

The indexed user action is `_backupNow` in `lib/features/settings/settings_page_backup_widgets.dart:199-216`. It loads local-backup settings and invokes `LocalAutoBackupService.createBackupNow(..., reason: 'manual')` at lines 205-207. The IO owner at `lib/core/services/local_auto_backup_service_io.dart:140-176` rejects an overlapping operation, then creates the `Backup now` directory. For `reason == 'manual'`, lines 198-218 build a timestamped path and write the encrypted archive, then save the success timestamp. `_dateTimeStamp` at lines 272-276 has one-second precision. Thus sequential identical explicit actions in the same second can target the same path and overwrite an artifact; later actions can create a second path. Static source shows this behavior, but not the owner's expected replay contract or a UI-route outcome.

The existing `test/runtime_audit_t01c_m03_w1_local_auto_backup_retry_test.dart` (SHA-256 `ae5b566f5648447da4347f2a924a78808c0badf2cfac61f4760b724ba78bec61`) tests `reason: 'auto'` plus `runDueBackup`: the daily filename is date-scoped and the expected same-day replay leaves one file. It does not enter the Settings “Backup now” action or establish its manual replay semantics. The source SHA-256 values are `23e99a805978830d7be12a3c4ee9b0a4c0b23390d8babc0c626063696bc0765e` (`settings_page_backup_widgets.dart`) and `0067983eea5c450ea4694e8947d78d5772ea3ea1b2050cd4b88fbf56c7cbd1a2` (`local_auto_backup_service_io.dart`).

## Owner question

For `SYS-028.retry_idempotency`, should two deliberate “Backup now” actions preserve two recoverable manual archives, or should identical/repeated intent be collapsed into one archive? Recommendation: treat distinct deliberate actions as distinct outputs and make the file identity collision-safe; preserve replay behavior only when the same operation is actually retried after an uncertain outcome. Impact: the answer determines the independent artifact-count and byte-readback oracle for this key. No production change is authorized in this phase.

A focused future witness should drive the Settings action twice, assert the chosen artifact cardinality and filenames, independently read the `.vtb` bytes, and check the durable last-success value. Execution remains `NOT_RUN`.
