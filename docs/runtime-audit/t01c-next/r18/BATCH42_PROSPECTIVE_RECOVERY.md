# Batch 42 — prospective physical recovery candidate

Base `21a0e065841eda171d6aa1072af1a65ef07c01f1`. Execution `NOT_RUN` throughout. This candidate changes no historical acceptance or applicability. The original D09 historical evidence gaps remain.

| Requirement | Authored candidate | Limit |
| --- | --- | --- |
| AUX-073.reversal | Native file opening archives committed SQLite state before Drift can run foundation normalization. A file-backed test seeds distinct duplicate IDs, invokes the native opening boundary, verifies the winner, then recovers exact duplicate rows into a separate SQLite file. | Does not recover duplicate rows deleted before capture, or restore duplicates into a live constrained store. |
| AUX-074.reversal | Same full physical archive precedes account seeding and Arabic-label migration. The authored fixture restores the exact prior account, payment, center, branch, setting, location and drawer data and preserves a journal row. | No restoration of historical values overwritten before capture. |
| AUX-063.reversal | Startup flushes pending writes, determines its actual main SQLite path and captures the pre-cutover database before Phase 4 closure; failure follows the existing stock-mutation block. The authored startup fixture checks the prospectively recovered quantity, pre-cutover closure/lock and completed active store. | No evidence of an earlier cutover's preimage. No in-place reversal of posted stock. |
| AUX-034.reversal | The installer path captures the current SQLite image with source app version and target release identity before dispatch. A separate toolkit verifies the old manifest version/build, installer size/hash and restores a linked copy without executing the installer. | The actual old installer publisher and physical Windows downgrade/restore remain unverified. A prepared kit does not prove an installed rollback. |

## Implementation

The underlying SQLite online backup API copies committed WAL pages without schema migration (see https://pub.dev/documentation/sqlite3/latest/sqlite3/Database/backup.html). The archive has a unique local directory and a commit marker containing schema version, byte size and SHA-256; the recovered database is independently verified. The tools create new directories and never overwrite the live database.

- `dart run tool/recover_sqlite_checkpoint.dart <checkpoint-directory> <output-parent>` prepares a raw read-only inspection copy.
- `dart run tool/prepare_windows_rollback.dart <checkpoint-directory> <previous-installer> <independently-trusted-previous-manifest> <output-parent>` prepares an offline kit, not an installation or live restore.

Important review gates before enabling on central: no old backup is represented as pre-migration evidence. The new automatic capture is conservative and may create up to two full copies each startup, affecting time and disk usage. Retention, authorization and filesystem ACL/encryption policy must be reviewed before integrating; the raw file contains the same sensitive data as the source SQLite and must stay under protected local storage. There is a gap between backup completion and the operation's first write; concurrent external writers must be excluded or guarded before production rollout. Installer rollback also requires independent publisher provenance and compatibility. No runtime, analyzer, build, Actions, installer, app or main merge was executed. All intended behavior is source-only until verified.

## Supersession

Batch 43 replaces the unconditional archive policy with a foundation input fingerprint and Phase 4 recovery preflight, adds a process lock, transaction-scoped capture and successful-operation linkage. See BATCH43_RECOVERY_SCOPE_AND_REVIEW.md. This original candidate description is preserved as history.
