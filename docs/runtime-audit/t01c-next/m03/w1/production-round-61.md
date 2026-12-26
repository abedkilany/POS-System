# M03 W1 production round 61 — AUX-027 due-path environment blocker

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: retain `BLOCKED / ENVIRONMENT`; no source or test change is authorized by this static-only phase.

## Owning path and existing limit

After login, `MainShell._startBackupsAfterLogin` waits 15 seconds, requires a mounted shell and active user, then invokes local and Google Drive due checks (`app_split_01.dart:143-165`). The Google Drive owner `runDueBackup` reads settings, requires Host + enabled + client + authorized, then reads `DateTime.now()`, applies the fixed local 02:15 threshold and same-day artifact check, and calls `createBackupNow(..., reason: 'auto')` only when due (`google_drive_backup_service_split_02.dart:363-379`). There is no injectable clock at this boundary.

Existing relevant test: `test/runtime_audit_t01c_m03_w1_google_drive_due_concurrency_test.dart`, selector `automatic Google Drive due check does not overlap an active upload`, lines 13-83, SHA-256 `15c117a8b9a7a91a5ede65f429b587cd1e629fd3472e9d42ba916ce22a4713ca`. It invokes `runDueBackup` while `_isRunning` is already true; the method exits at its first guard before reaching the due gate. It establishes concurrency suppression only, not a successful scheduled run. Other manual `createBackupNow` artifact tests likewise bypass the startup and clock branches.

Source SHA-256: `8aa77b5851a2752a766fe45d9a374ef0c13da8e0a4a4db954c7ae54b5302dea9` (`app_split_01.dart`) and `2ab34dc192a99246896acec70658d25627ee5cb02ddf579e91d7285bc9219bb8` (`google_drive_backup_service_split_02.dart`).

## Safe approach and prerequisite

A deterministic normal due witness needs a clock seam or controlled wall-clock boundary, an active logged-in Host, configured authorized Drive settings, and an isolated controlled Google Drive transport/artifact observer. The startup delay and current clock prevent reliable entry into the due branch; no app execution/build and no production seam change are allowed here. Treat this as an environment prerequisite, not proof of runtime failure. Keep `AUX-027.normal` blocked until a separately authorized clock seam or controlled wall-clock test setup exists. Execution remains `NOT_RUN`.
