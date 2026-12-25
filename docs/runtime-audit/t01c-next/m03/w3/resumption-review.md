# M03-W3 resumption evidence review

**Review mode:** static source, manifest, and assertion inspection only. Tests, analyzer, build, app and GitHub Actions were not run. Every execution state remains `NOT_RUN`.
**Exact central checkpoint:** `4942e1c3a6f4de7e365ba161adbd11267fb25875`.
**Authoritative ownership filter:** `tracking_manager=M03` and `tracking_lane=M03-W3`.
**Worker branch base:** `audit/t01c/next/m03/w3` at `7f4858c9abb700facff3d6f7963683b3608800d`.
**Scope:** M03-W3 only. No application code or M01/M02-owned path was changed.

## Current open count

The exact checkpoint has **155 open M03-W3 pairs**: `MISSING` 121, `PARTIAL` 30, `BLOCKED` 4. The prior 132 count used the legacy `manager` column; it omitted 23 W3 rows whose legacy manager field is empty.

## Open keys by ledger reason

### BLOCKED — AXIS_NOT_INDEPENDENTLY_CERTIFIED (1)

`SYS-043.failure_atomicity`

### BLOCKED — NO_WORKER_CLAIM (3)

`AUX-066.failure_atomicity`, `SYS-043.physical_reads_writes`, `SYS-043.restart`

### MISSING — NO_WORKER_CLAIM (121)

`AUX-005.concurrency`, `AUX-005.cross_module`, `AUX-005.failure_atomicity`, `AUX-005.restart`, `AUX-005.retry_idempotency`, `AUX-009.concurrency`, `AUX-009.cross_module`, `AUX-009.failure_atomicity`, `AUX-009.invalid_boundary`, `AUX-009.normal`, `AUX-009.permissions`, `AUX-009.physical_reads_writes`, `AUX-009.restart`, `AUX-009.retry_idempotency`, `AUX-009.sync`, `AUX-011.concurrency`, `AUX-011.cross_module`, `AUX-011.failure_atomicity`, `AUX-011.invalid_boundary`, `AUX-011.normal`, `AUX-011.permissions`, `AUX-011.physical_reads_writes`, `AUX-011.restart`, `AUX-011.retry_idempotency`, `AUX-011.sync`, `AUX-013.concurrency`, `AUX-013.retry_idempotency`, `AUX-019.permissions`, `AUX-022.concurrency`, `AUX-022.cross_module`, `AUX-022.invalid_boundary`, `AUX-022.normal`, `AUX-022.permissions`, `AUX-022.physical_reads_writes`, `AUX-022.restart`, `AUX-022.retry_idempotency`, `AUX-024.concurrency`, `AUX-024.failure_atomicity`, `AUX-024.restart`, `AUX-024.sync`, `AUX-031.permissions`, `AUX-031.physical_reads_writes`, `AUX-031.restart`, `AUX-035.invalid_boundary`, `AUX-035.normal`, `AUX-035.permissions`, `AUX-035.physical_reads_writes`, `AUX-035.restart`, `AUX-039.permissions`, `AUX-039.restart`, `AUX-041.concurrency`, `AUX-041.reversal`, `AUX-042.permissions`, `AUX-046.failure_atomicity`, `AUX-046.retry_idempotency`, `AUX-047.concurrency`, `AUX-047.permissions`, `AUX-047.restart`, `AUX-047.retry_idempotency`, `AUX-057.concurrency`, `AUX-057.invalid_boundary`, `AUX-057.physical_reads_writes`, `AUX-057.retry_idempotency`, `AUX-058.concurrency`, `AUX-075.concurrency`, `AUX-075.cross_module`, `AUX-075.failure_atomicity`, `AUX-075.invalid_boundary`, `AUX-075.normal`, `AUX-075.permissions`, `AUX-075.physical_reads_writes`, `AUX-075.restart`, `AUX-075.retry_idempotency`, `AUX-075.sync`, `AUX-078.concurrency`, `AUX-078.cross_module`, `AUX-078.failure_atomicity`, `AUX-078.invalid_boundary`, `AUX-078.normal`, `AUX-078.permissions`, `AUX-078.physical_reads_writes`, `AUX-078.restart`, `AUX-078.retry_idempotency`, `AUX-078.sync`, `AUX-082.concurrency`, `AUX-082.cross_module`, `AUX-082.failure_atomicity`, `AUX-082.invalid_boundary`, `AUX-082.normal`, `AUX-082.physical_reads_writes`, `AUX-082.restart`, `AUX-082.retry_idempotency`, `AUX-082.sync`, `SYS-018.retry_idempotency`, `SYS-023.concurrency`, `SYS-023.cross_module`, `SYS-023.failure_atomicity`, `SYS-023.invalid_boundary`, `SYS-023.normal`, `SYS-023.permissions`, `SYS-023.physical_reads_writes`, `SYS-023.restart`, `SYS-023.retry_idempotency`, `SYS-023.sync`, `SYS-028.retry_idempotency`, `SYS-029.concurrency`, `SYS-029.cross_module`, `SYS-029.failure_atomicity`, `SYS-029.permissions`, `SYS-029.restart`, `SYS-034.invalid_boundary`, `SYS-034.permissions`, `SYS-039.concurrency`, `SYS-039.cross_module`, `SYS-039.failure_atomicity`, `SYS-039.invalid_boundary`, `SYS-039.permissions`, `SYS-042.invalid_boundary`, `SYS-042.permissions`, `SYS-042.restart`, `SYS-043.permissions`

### PARTIAL — AXIS_NOT_INDEPENDENTLY_CERTIFIED (4)

`AUX-058.failure_atomicity`, `SYS-018.failure_atomicity`, `SYS-028.failure_atomicity`, `SYS-036.retry_idempotency`

### PARTIAL — HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF (23)

`AUX-005.invalid_boundary`, `AUX-005.normal`, `AUX-005.permissions`, `AUX-005.physical_reads_writes`, `AUX-010.cross_module`, `AUX-010.normal`, `AUX-010.physical_reads_writes`, `AUX-010.restart`, `AUX-024.cross_module`, `AUX-024.invalid_boundary`, `AUX-024.normal`, `AUX-024.physical_reads_writes`, `AUX-024.retry_idempotency`, `AUX-042.concurrency`, `AUX-042.failure_atomicity`, `AUX-042.invalid_boundary`, `SYS-004.permissions`, `SYS-004.restart`, `SYS-014.invalid_boundary`, `SYS-014.normal`, `SYS-014.permissions`, `SYS-014.retry_idempotency`, `SYS-014.sync`

### PARTIAL — W19-PEER-SCOPE (1)

`SYS-040.sync`

### PARTIAL — W22-UPDATE-ENTRY-POINT (2)

`AUX-031.invalid_boundary`, `AUX-031.normal`

## Existing witness review

- `AUX-042.invalid_boundary` has an existing exact W3 witness in `test/runtime_audit_t01c_m03_w3_integrity_test.dart`, selector “M03 diagnostics integrity action reports a known invalid stored record.” Static assertions directly insert a row with an invalid digest, invoke the Diagnostics integrity button, and check the exact failure result, scanned-row count, and first-invalid row ID. This is a candidate claim only; it remains `NOT_RUN` and the central ledger was not edited.
- `SYS-018.failure_atomicity` and `SYS-028.failure_atomicity` cite W20/W17 test paths that are absent at the exact checkpoint tree. Their assertions cannot be independently reviewed or reproduced from this checkpoint.
- `SYS-036.retry_idempotency` cites a present W18 SQL test. The case runs the same SQL twice and verifies the final value after reopen, but does not verify stable request identity, audit-event cardinality, or other repeated side effects. It does not establish the requested retry contract.
- `SYS-040.sync` cites a present W19 settings test. It verifies persisted local Direct transport/bootstrap configuration; it does not create or observe a queued/applied peer event, acknowledgment, or transfer.
- `AUX-058.failure_atomicity` cites a present W18 busy-checkpoint case. It invokes `SqliteMigrationManager.shutdown` directly and checks manager state plus committed WAL data after reopen. It does not invoke the indexed application window-close/drain route or inspect its producer/queue side effects.
- `AUX-031.normal` and `AUX-031.invalid_boundary` cite a W22 update-manifest test path absent from the checkpoint tree. The ledger’s stated gap is also substantive: parsing metadata does not drive the indexed Settings update-check action, fetch, or feedback.
- Historical candidates for the 23 unclaimed partial rows are helper/service/model or recovery tests, not the indexed owner operation: `LEG-454/455` exercise recovery-file validation rather than the Settings recovery action; `LEG-297/303` cover AppIdentity JSON only; `LEG-151` covers assistant service input validation; `LEG-094/153/477/504/506` cover AppStore or SQLite startup slices rather than the full app startup action; `LEG-533` and `AUD-R45-SYNC-ENTITY-FAMILIES` cover sync-domain/replay slices rather than the auto-sync controller; `LEG-154/155/157/158` cover audit recovery service behavior rather than the indexed Diagnostics action. No broader claim is justified from those declarations.

## First W3 candidate batch

- `AUX-005.invalid_boundary`: a new UI test submits whitespace through `AssistantChatPage`. Source review confirms `_sendQuestion` trims the input and returns before provider settings or history creation. Assertions inspect the durable conversation count and verify the chat remains mounted with no settings page; execution stays `NOT_RUN`.
- `AUX-042.invalid_boundary`: the existing invalid-chain UI case is added to the W3 worker claim manifest as a candidate, with its selector and exact assertions above. No ledger status is changed.

Architect decisions after the exact checkpoint accepted `AUX-042.invalid_boundary` (decision 127) and `AUX-005.invalid_boundary` (decision 128), both as static evidence with execution still `NOT_RUN`. These decisions are reflected in the architect ledger; this worker branch does not rewrite it.

`AUX-047.retry_idempotency` was rejected as a candidate and remains open. `renameConversation` writes `updated_at` on every replay, while the proposed witness checked only the title, ID and turn count. Those assertions omitted a changed durable side effect. The proposed test and worker claim were removed; no idempotency is inferred without an owner contract.

Architect subsequently accepted the `AUX-039.permissions` Diagnostics route witness as static evidence; its execution remains `NOT_RUN`.

## Next W3 candidate

- `SYS-039.permissions`: a new DatabasePage test unlocks the view, switches to a database-view-only actor, attempts selected-key deletion, and checks that no confirmation opens and the exact `local_key_values` row remains unchanged. Source review at `database_page_methods_03.dart#L256-L260` confirms `_confirmDeleteKey` returns before the destructive dialog unless `canManageDatabase` is true. The architect accepted this candidate; execution remains `NOT_RUN`.

## Follow-up route scan (architect-resume `1a23844d528838fa068273cf3e91a57c2129caa5`)

- `SYS-034.invalid_boundary` was inspected at `database_page.dart#L77-L103` and `database_page_methods_01.dart#L269-L278`. An unmatched table-search query only filters sidebar keys; it does not define or produce an empty data-view outcome for the still-selected table. A test asserting empty rows would therefore overstate the source contract.
- `SYS-034.permissions` was accepted by Architect. The candidate browse test and worker claim were removed to avoid repeating accepted coverage.
- `AUX-046.retry_idempotency` was rejected as a safe new candidate after reviewing `_loadSavedConversation` and `AssistantChatHistoryStore.loadConversation` (`assistant_chat_page_split_02.dart#L128-L189`, `assistant_chat_history_store.dart#L96-L124`). Opening a saved conversation executes an UPDATE that converts pending turns to interrupted and changes their timestamps. Reopening can therefore have a durable effect, and a completed-conversation-only replay would not establish the broader indexed retry contract.
- `SYS-043.permissions` was inspected at `sync_monitoring_section_split_01.dart#L663-L690`. The clear-trace button has no actor permission check in the indexed widget callback; the exact allowed/restricted actor contract is not defined by this source slice, so no denial assertion was inferred.
- `SYS-018.retry_idempotency` remains open after source inspection. `requestHostTransfer` writes a fresh `requestedAt` value and records a sync change on each invocation (`app_store_identity_users.dart#L459-L484`); the Settings route may also send each replay to the configured Direct control plane (`settings_page_sync_pairing_actions.dart#L227-L239`). No stable operation ID or deduplication contract is present in the cited path.
- `SYS-028.retry_idempotency` remains open after source inspection. Local manual backups use timestamp-named files (`local_auto_backup_service_io.dart#L198-L205`), so a second request is a distinct artifact; no same-operation replay identity is defined.
- `SYS-036.retry_idempotency` remains open after source and assertion inspection. Arbitrary SQL execution exposes no request identity, and the cited W18 test checks a final row value after repeated SQL without checking exact audit-event cardinality or other repeated side effects. That is not sufficient to claim retry idempotency.

The attempted `AUX-001.permissions` candidate was withdrawn after Architect confirmed the exact checkpoint already has this pair `ACCEPTED_NOT_RUN` with a restricted-actor MaintenancePage disabled-control witness. The duplicate test and claim were removed. This service-level witness must not be used to duplicate the existing route evidence. `AUX-041.permissions` and `AUX-053.permissions` are also already `ACCEPTED_NOT_RUN` at Architect head and were excluded from new work.

`AUX-005.permissions` is a new candidate. Its UI test seeds valid provider configuration and consent, applies a session with no report-view permission, submits a question, checks all six `_hasReportAccess` inputs are false, and asserts the explicit denial message plus zero persisted conversations. Static review of `assistant_chat_page_split_02.dart#L26-L32` and `#L291-L337` confirms the permission gate returns before history creation or provider invocation. The worker claim is recorded; execution remains `NOT_RUN`.

`SYS-023.permissions` is another candidate. The new test applies an actor with no `syncManage` grant and directly invokes `clearLocalOnlyPendingSyncChanges`, the exact domain operation called by `_clearInvalidPendingChanges`. It expects the source-defined `StateError` and compares SQLite rows for the sync changes, queue and sequence keys plus in-memory pending count before and after. Static review confirms the permission check is the first statement in the UI route and underlying domain operation. The test avoids relying on the dashboard button, which is only present for a client with a nonzero active pending queue. Execution remains `NOT_RUN`.

`SYS-029.permissions` is a third candidate. The test seeds automatic Drive backup settings, applies an actor with no backup grants, mounts SettingsPage, and asserts the backup settings section and save action are absent. It reloads every persisted setting field and compares it with the pre-route snapshot. Static review of `settings_page.dart#L113-L116` and `#L198-L205` shows the backup section is only constructed for `backupExport`, `backupRestore`, or `backupManage`; no Drive connection is needed to exercise this route gate. Execution remains `NOT_RUN`.

`AUX-019.permissions` is another candidate. A `settingsView`-only actor with no provider configuration submits a question in AssistantChatPage; the exact `_sendQuestion` branch opens AssistantProviderSettingsPage before the report-access check. The test asserts that route appears and no conversation was persisted. This follows the existing SettingsPage route contract, where `settingsView` grants access to assistant settings. Static review covers `assistant_chat_page_split_02.dart#L249-L264` and `#L291-L303`, and `settings_page.dart#L102-L135`. Execution remains `NOT_RUN`.

`SYS-042.invalid_boundary` is a further candidate. A backup manager opens automatic Drive settings seeded as authorized with an empty folder ID. The test confirms connected status, verifies the copy-folder-link action is absent, and reloads settings to confirm the folder remains empty. Source review of `settings_page_backup_widgets.dart#L576-L585` and `#L875-L881` confirms the empty-ID return and the UI’s nonempty-folder condition; the fixture avoids an external Drive call. Execution remains `NOT_RUN`.

`SYS-042.permissions` is covered by the no-backup-grant SettingsPage test as a second exact control. Its fixture now seeds a connected Drive account and nonempty folder ID so the link action would be available inside the section; the restricted actor cannot reach that route or the copy action, and the test confirms the connection and folder state remain unchanged. No clipboard call is made. This candidate is `NOT_RUN`.

`AUX-047.permissions` is a scoped history-privacy candidate. The test creates a completed conversation under one user, switches to a distinct signed-in user in the same fixture store, opens the actual history dialog, and asserts the conversation title plus rename/delete controls are absent while one persisted conversation still exists. Static review of `assistant_chat_history_store.dart#L70-L85` and `#L420-L428` confirms list filtering uses a store-and-user scope hash; `assistant_chat_history_dialog.dart#L48-L60` and `#L158-L203` show that only the filtered list receives rename/delete controls. Execution remains `NOT_RUN`.

`AUX-013.concurrency` is a deterministic checkpoint overlap candidate. It starts two `createVerifiedCheckpoint` calls on the isolated Host fixture, expects one verified result and one running-state `StateError`, then asserts exactly one nonempty checkpoint artifact and one `recovery_checkpoint_created` audit row. Static review of `local_auto_backup_service_io.dart#L140-L157` confirms the first call sets the process-local running guard before asynchronous backup work; `disaster_recovery_service_io.dart#L82-L100` confirms both calls enter through the indexed verified-checkpoint service. Execution remains `NOT_RUN`.

`SYS-004.permissions` is a restricted-role candidate for the recovery identity download. A session with `backupExport` only can enter Settings backups, but cannot use the `download_recovery_file` action, which requires `backupRestore` or `backupManage`. The test verifies the rendered button is disabled and no file-picker request is emitted. Static source review covers `settings_page.dart#L113-L116`, `#L198-L205`, and `settings_page_sections.dart#L748-L759`. Execution remains `NOT_RUN`.

`AUX-042.permissions` uses the same restricted Maintenance Diagnostics route witness as `AUX-039.permissions`. The test now explicitly asserts the audit-integrity verification control is absent in addition to the DiagnosticsPage route being inaccessible. The scope is only route denial for the restricted actor; there is no claim about integrity-action authorization after page access. Execution remains `NOT_RUN`.

`SYS-004.normal` has an exact recovery-identity export witness in the existing `test/runtime_audit_t01c_m03_recovery_test.dart`, but Architect has accepted this pair at the current head. It is excluded from worker claims to avoid duplicate evidence.

`SYS-004.restart` was accepted by Architect at `3ca5a5a`. The W3 witness is in `test/runtime_audit_t01c_m03_w3_recovery_identity_restart_test.dart`: it stores a known identity in a file-backed fixture, closes the original fixture through an idempotent orderly shutdown, store disposal, and database reset path, then opens a fresh fixture against the same SQLite file. It drives the Settings recovery-identity export through its confirmation dialog and an isolated save picker. The assertions check persisted store and branch IDs, the exact reopened recovery key in the exported file, and one picker request. Execution remains `NOT_RUN`; no runtime result is claimed. The route/source was reviewed at `settings_page_backup.dart#L122-L184`; no application code or central ledger was changed.

`SYS-039.invalid_boundary` remains open after reviewing `database_page_methods_03.dart#L256-L279` and the database table menu in `database_page_methods_01.dart#L543-L591`. The UI offers deletion only for the currently selected key from the loaded database entries; after confirmation, `_confirmDeleteKey` deletes that selected key and refreshes. The source defines no behavior for an invalid key identifier, and an absent key cannot be selected through this UI. A test would need to invent an invalid-input route or an expected no-op/error result, so no witness was added. `SYS-039.failure_atomicity` is also unsuitable for a new claim from this seam because deletion, audit insertion, and runtime refresh are sequential operations rather than a single transaction; no source contract establishes rollback across those side effects.

`AUX-013.retry_idempotency` remains open after reviewing `DisasterRecoveryService.createVerifiedCheckpoint` (`disaster_recovery_service_io.dart#L82-L117`) and `LocalAutoBackupService.createBackupNow` (`local_auto_backup_service_io.dart#L140-L205`). The service has a process-local running guard for concurrent requests, but a later replay after completion creates a new timestamp-based artifact, updates verification/checkpoint metadata, and appends another `recovery_checkpoint_created` audit row. No stable request identity or same-operation replay contract is present, so a second-call artifact count or final metadata assertion would not establish idempotency.

`SYS-028.failure_atomicity` is a narrow candidate on the existing manual-backup destination-boundary test. It configures a regular file as the destination root; the first `Directory.create(recursive: true)` in `LocalAutoBackupService.createBackupNow` fails before backup bytes are generated or written (`local_auto_backup_service_io.dart#L160-L184`). The test checks the Settings failure feedback, unchanged blocker-file bytes, no created artifacts, and an unchanged durable last-success timestamp. It claims only this early destination-creation failure path, not failures after backup serialization or during artifact writes. Execution remains `NOT_RUN`.

`SYS-023.normal` is a direct sync-domain candidate in `test/runtime_audit_t01c_m03_w3_clear_sync_normal_test.dart`. A local LAN Client fixture and saved local LAN settings allow `updateDeviceName` to enqueue exactly one `app_identity` update without starting a socket or control-plane request. The witness calls `clearLocalOnlyPendingSyncChanges`, the exact domain operation used by Settings `_clearInvalidPendingChanges` (`settings_page_sync_pairing_actions.dart#L589-L616`), and compares in-memory pending state plus independently read SQLite `local_key_values` entries for sync changes, queue, and sequence. It does not claim the Settings confirmation-dialog interaction. Source review covers `app_store_identity_users.dart#L64-L87`, `app_store_persistence_sync_core_outbox.dart#L279-L301`, and `app_store_persistence_sync_core_dirty_writes.dart#L564-L590`. Execution remains `NOT_RUN`.

Architect accepted `SYS-023.normal` and `SYS-023.physical_reads_writes` at the current review head. The accepted scope is the exact sync-domain clear operation and the independent in-memory/SQLite pre/post state evidence above. `SYS-023.cross_module` remains open because no Settings confirmation route or separate receiving module is exercised.

`AUX-057.invalid_boundary` was accepted by Architect at `a15619e`. The witness in `test/runtime_audit_t01c_m03_w3_connection_indicator_boundary_test.dart` seeds malformed LAN settings for a local-only Client and mounts the actual `HostConnectionIndicator`. Static source review confirms `LanSyncSettings.load` falls back on malformed JSON (`lan_sync_service_io.dart#L390-L411`), and `_readLanStatus` presents disabled status because the Client identity is not configured for LAN (`app_split_03.dart#L190-L224`). Since the fixture transport is local-only, the indicator does not call LAN or Direct status services. The test checks the Client role, exact LAN-disabled menu row, and unchanged malformed setting. Execution remains `NOT_RUN`.

`AUX-057.physical_reads_writes` was accepted by Architect at witness head `e4dfff8`. The indicator reads the LAN configuration via `LanSyncSettings.load`, and the test independently queries `fixture.database` directly for the exact `local_key_values` row afterward. This avoids relying on the LocalDatabaseService in-memory mirror for the physical-state assertion. No network or transport state is claimed.

`AUX-082.normal` and `AUX-082.physical_reads_writes` have a new candidate in `test/runtime_audit_t01c_m03_w3_sync_outbox_reconcile_test.dart`. The fixture is a local LAN Client with a saved local LAN configuration and active LAN transport. `updateDeviceName` creates one real pending `app_identity` change and queue item; the test removes only the serialized queue value, directly verifies the change-without-queue gap in SQLite, then calls `reloadAllAfterDatabaseChange`. Static source review confirms the reload reads changes/queue and invokes `_reconcileUnsyncedChangesWithQueue` (`app_store_startup_migrations_deferred_loading.dart#L495-L585`), which recreates the deterministic pending host queue item for a same-device unsynced Client change (`app_store_persistence_sync_core_outbox.dart#L320-L372`). It asserts the exact change ID and queue target/status in memory and SQLite, plus unchanged sequence. No sync transport is started; execution remains `NOT_RUN`.

The other reviewed routes remain open. No central ledger status was changed in this scan.

## Resume point

Continue on `audit/t01c/next/m03/w3-resume` from the follow-up commit containing this report and candidate tests. Keep unresolved central statuses open pending independent Architect review. Preserve every execution state as `NOT_RUN`.
