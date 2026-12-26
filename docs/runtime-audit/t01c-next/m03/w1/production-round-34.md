# M03 W1 production round 34

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: unavailable for introspection; not verified.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions were run.
- Branch: `audit/t01c/next/m03/w1-production`.

## AUX-011.permissions

No status change. Static inspection of `UnifiedAutoLanSyncController` and
`UnifiedAutoDirectSyncController` found transport, device-role, setup, and
auto-sync gates, but no user permission check. App startup starts background
controllers for any non-null active user. The sources do not define a
restricted-user policy for background sync, so a test that merely observes a
restricted actor's sync would not establish authorization or denial. Kept
`MISSING`; no behavioral claim was authored.

## SYS-028.retry_idempotency

No status change. The manual local backup action invokes
`LocalAutoBackupService.createBackupNow(..., reason: 'manual')`. Each call
exports current state and writes a timestamp-named artifact. There is no
stable operation identity or documented replay contract. Same-second filename
collision is not sufficient evidence of idempotent retry semantics. Existing
automatic-backup artifact reuse does not cover this manual operation.

## AUX-070.sync

Added `test/runtime_audit_t01c_m03_w1_backup_import_direct_sync_test.dart` for
the actual Settings backup-import action with a Host in Direct mode. It
asserts that a selected imported product results in a `sync_changed` Host
publication carrying `relayKind: host_publish`, `changed`, store and branch
identity, current authoritative sequence, and positive pending count; after
publication the Host queue is empty. The test has not been run. The witness is
limited to the backup-import Host relay publication/ACK boundary.
