# M03 W1 production round 58 — SYS-031 Drive disconnect failure split

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: retain `PARTIAL / IMPLEMENTATION_DEFECT`; the suspected defect is a source-backed multi-key persistence split, not an executed failure claim.

## Source trace and invariant

`GoogleDriveBackupService.disconnect` reads current settings and calls `saveSettings` with `enabled=false`, empty refresh/access tokens, and cleared expiry (`google_drive_backup_service_split_02.dart:105-113`). `saveSettings` writes enabled, client ID, secrets, folder, and tokens sequentially (`:77-89`), then clears secure keys and writes expiry/daily/weekly/monthly counts (`:90-102`). There is no transaction across those setting writes. If the final monthly-count write fails, enabled and tokens may already be cleared while client ID and count remain at prior values. The expected invariant is either a complete disconnect postimage or unchanged preimage; a partial credential/settings combination must not be exposed as success.

Existing unrun witness: `test/runtime_audit_t01c_m03_w1_google_drive_disconnect_failure_atomicity_test.dart`, selector `late disconnect write failure exposes partial Drive settings update`, lines 9-43, SHA-256 `578f7c9ea7471901fffb3ecb108631be4a0ba674c3f5d4cc118d0bb8d676314a`. It configures a populated Drive settings preimage, injects a SQLite abort on the final monthly-count write, awaits the actual `disconnect` service call, and reloads settings. Assertions expect `enabled=false` and empty tokens while client ID and monthly count remain at preimage. This is scoped to the selected late write; it does not cover every failure point or UI handling.

Source SHA-256: `2ab34dc192a99246896acec70658d25627ee5cb02ddf579e91d7285bc9219bb8` (`google_drive_backup_service_split_02.dart`).

## Proposed future remediation and witness

No production changes are authorized. A minimal future fix candidate is a single transactional write for all disconnect fields (including secure-key clearing) or an explicitly staged state transition that preserves a consistent preimage on error. After authorization, inject failure at each persistence boundary and independently compare all settings keys before/after; confirm the caller reports failure and that retry yields a complete disconnected state. Existing evidence remains `NOT_RUN`.
