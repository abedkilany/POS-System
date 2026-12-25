# M03-W1 resume review 01

Static review only; no test, analyzer, build, app, or Actions execution was performed. Execution remains `NOT_RUN`. This note does not edit the central ledger or make a worker acceptance.

## Ledger snapshot

At checkpoint `4942e1c3a6f4de7e365ba161adbd11267fb25875`, use `tracking_manager` for the manager totals: M03 has 464 open pairs, with M03-W1 147 (122 `MISSING`, 21 `PARTIAL`, 4 `BLOCKED`), M03-W2 162, and M03-W3 155. The earlier 407 total came from the legacy `manager` field and was incorrect.

The architect subsequently accepted `SYS-009.permissions` in decision 125 on the architect-resume branch. The reviewed W1 test was `test/runtime_audit_t01c_m03_database_test.dart`, declaration `M03 database route denies a session without database grants`. It installs an empty-permission session, confirms database grants are absent, pumps `DatabasePage`, and asserts the denial message plus absence of the popup menu and SQL export action. That supports this exact route-level permission pair; it does not support SQL execution or mutation. After that decision, the W1 open count is 146: 121 `MISSING`, 21 `PARTIAL`, 4 `BLOCKED`.

## Existing open witness scan

Reviewed the 23 other W1 lane evidence claims that still overlap `MISSING` or `PARTIAL` rows. None adds an exact, independently supportable witness for the current key and axis; retain their current statuses. Main scope mismatches:

- `SYS-013.normal`, `.invalid_boundary`, `.permissions`, and `.sync`: settings-source assertions, a foreign-store Direct push, and a peer roundtrip do not exercise the indexed LAN pairing action through the settings route. The permission source assertion sees `requirePermission(syncManage)` but does not drive a restricted actor or verify denial and side effects.
- `SYS-005.normal`, `.invalid_boundary`, and `.sync`: the import case proves product/profile restoration and preserved server identity; the empty-manifest case exercises a helper rather than Direct recovery; the pending-work case does not exercise transport or acknowledgement.
- `AUX-051.cross_module`: PDF file existence, filename, extension, header, and EOF are asserted, but the central reason correctly requires a decoded report-content oracle.
- `AUX-007.calculation`: the XLSX test checks serialized fixture values `125` and `3`; it does not independently derive an amount or quantity.
- `AUX-020.physical_reads_writes` and `.concurrency`: the picker supplies fixture bytes rather than an independently read persisted file; the busy guard is inspected as source text, without overlapping operations.
- `AUX-025.physical_reads_writes` and `.cross_module`: database rows are read after direct transfer replay, but the test does not drive the indexed automatic Direct controller trigger.
- `AUX-026.normal`, `AUX-027.normal`, `AUX-032.normal`, and `AUX-056.invalid_boundary`: existing tests inspect source callbacks/branches; they do not execute the due backup or completed update paths, nor assert the invalid startup-updater outcome.
- `AUX-052.normal`: the test verifies the supported model-list response, not refresh and persistence through the indexed settings action.
- `AUX-069.failure_atomicity` and `AUX-076.normal`: tests assert source fragments for rollback/adoption; they do not inject a failed snapshot and inspect final state, or run registry adoption and inspect its result.
- `SYS-026.permissions`: the existing permanent-delete test does not use a restricted actor or prove denial and side-effect absence.
- `SYS-007.retry_idempotency`: clearing business data and retaining profile state does not replay the same reset intent or establish replay cardinality.
- `AUX-021.failure_atomicity`: `test/runtime_audit_control_plane_subscriber_atomicity_test.mjs` injects a store-update failure after an `app_accounts` update. Its stub appends `app_accounts` to `committedStatements`, then throws on `app_stores`, but the assertion expects the array to be empty. That assertion contradicts the stub's own call sequence and measures attempted queries rather than durable rows or a transaction rollback. The declaration is not suitable evidence without repair and an independent durable-state oracle; it was not run.

## First-batch test candidate

`AUX-052.normal` remains a worker review candidate and its central status is unchanged. `test/runtime_audit_t01c_m03_w1_assistant_model_refresh_success_test.dart:16` now pumps the owning `AssistantProviderSettingsPage`, enters a key, taps **Refresh models**, and runs the refresh under a deterministic `MockClient`. Assertions at lines 68–71 check `GET`, the Gemini models endpoint, and the exact API-key header. Lines 79–85 check the default selected model, the second supported model in the dropdown, and exclusion of a non-text embedding model. Static source review traced the UI action through `_refreshModels` to `AssistantProviderTransport.listModels`, including the same model filtering. The previous transport-only test did not pump the settings UI; this candidate does. It is unrun and requires independent architect review before any ledger disposition.

No application code changed. No test, analyzer, build, app, or Actions command was run.

## Second-batch test candidate

`SYS-013.permissions` remains a worker candidate with no central disposition changed here. `test/runtime_audit_t01c_m03_w1_sync_settings_permission_test.dart:15` pumps `SettingsPage` as a session with `settings.view` and `sync.view`, but without `sync.manage`. It opens the Sync section at line 47 and taps the LAN `ExpansionTile` switch; source inspection confirms that control calls `_saveSyncSettings`, whose first operation is `requirePermission(AppPermission.syncManage)` at `lib/features/settings/settings_page_sync_configuration.dart:227`. The test asserts that denial at line 63 and unchanged identity and persisted LAN settings at lines 66–67. This is an actor-specific denial and no-write witness for the exact settings save guard. It remains unrun and requires independent architect review.

## Remaining status categories

After the architect's decision 125, M03-W1 has 121 `MISSING` rows (`NO_WORKER_CLAIM`), 21 `PARTIAL` rows, and 4 `BLOCKED` rows. The partial rows are: `SYS-002.sync`; `SYS-005.normal`, `.invalid_boundary`, `.physical_reads_writes`, `.restart`, `.sync`; `SYS-013.normal`, `.invalid_boundary`, `.permissions`, `.sync`; `SYS-007.retry_idempotency`; `SYS-026.cross_module`, `.failure_atomicity`; `SYS-033.physical_reads_writes`; `AUX-021.failure_atomicity`; `AUX-025.invalid_boundary`, `.physical_reads_writes`, `.cross_module`, `.retry_idempotency`; and `AUX-052.normal`. They retain historical-signoff or axis-specific reasons recorded in the ledger.

The four blocked rows remain `SYS-002.cross_module`, `SYS-002.retry_idempotency`, and `SYS-002.reversal` (`M03-RESTORE-SELECTION`: restore replaces extra inventory state, so selected-scope isolation/replay/reversal is not shown), plus `AUX-059.failure_atomicity` (`M03-SYNC-ATOMICITY`: application state and durable change/queue/sequence writes are separate and no atomicity/compensation contract is established).

No application, test, ownership, central status, or execution field was changed.

## SYS-005.permissions candidate (NOT_RUN)

At architect-resume checkpoint `1a23844`, `SYS-005.permissions` is still OPEN/MISSING with the ledger instruction to drive the action as a restricted actor and verify denial. Added `test/runtime_audit_t01c_m03_w1_direct_recovery_permission_test.dart`, selector `existing-store Direct recovery denies a backup manager without sync-manage permission`. The test sets a non-empty `hostDeviceId` so `SettingsBackupActions.recoverExistingStore` takes the existing-business-store branch (`lib/features/settings/settings_page_backup.dart:197-215`), then calls that public action through a tapped button with `settings.view` and `backup.manage` but no `sync.manage`. It checks the localized permission denial and compares identity and persisted Direct settings before/after. This directly exercises the authorization guard and verifies no identity/settings mutation; it does not claim successful authorized recovery. Worker evidence records this as a candidate only; no central status or execution state changed. Tests remain `NOT_RUN`.

## SYS-026.permissions candidate (NOT_RUN)

Added `test/runtime_audit_t01c_m03_w1_device_delete_permission_test.dart`, selector `sync viewer cannot permanently delete a host registry device without sync-manage permission`. The fixture seeds one active `HostRegistryDevice` and marks the same device wipe-pending, which exposes the exact permanent-delete row action. The test pumps `SettingsPage` as a `settings.view`/`sync.view` actor without `sync.manage`, taps that action, checks the thrown permission denial, then compares the persisted host registry and wipe-pending IDs before and after. This covers the exact restricted-actor gate and no-mutation result for the action. Worker evidence records a review candidate only; central status is unchanged and execution remains `NOT_RUN`.

The architect has accepted `SYS-005.permissions` and `SYS-013.permissions` on its branch after the older counts above were recorded; this worker note does not update any central counts or statuses.

## SYS-022.physical_reads_writes candidate (NOT_RUN)

Added `test/runtime_audit_t01c_m03_w1_direct_pairing_persistence_test.dart`, selector `Direct pairing code action persists the server-issued code and expiry`. It pumps the SettingsPage Sync UI with a Direct-enabled Host and wraps the route in a deterministic `http.runWithClient` seam: the entitlement GET authorizes Direct and the pairing-create POST returns a fixed code and expiry. The test then independently reads the saved `DirectSyncSettings`, `direct_pairing_code_v1`, and `direct_pairing_expires_at_v1` via `LocalDatabaseService`, plus asserts the POST method and Direct transport payload. The action is `settings_page_sync_pairing_actions.dart:528-583`; its local persistence occurs at lines 545-578. This witnesses the exact local persisted output and outgoing service request. Worker evidence records a candidate only; central status is unchanged and execution remains `NOT_RUN`.

The same `SYS-022.physical_reads_writes` witness is also proposed for `SYS-022.cross_module`, limited to its UI → `UnifiedSyncFactory` → Direct pairing HTTP consumer boundary: the test captures the create POST, checks its Direct transport payload, and observes the returned code/expiry in local persistence. It does not claim that another client successfully consumes the code or finishes pairing. This is a separate review candidate only, with no central status change.

## SYS-026.cross_module candidate (NOT_RUN)

Added `test/runtime_audit_t01c_m03_w1_device_delete_cross_module_test.dart`, selector `permanent device delete updates the host registry and Direct control plane`. It seeds the exact active host-registry row in wipe-pending state, drives the Monitoring row action and confirmation as a `sync.manage` actor, and wraps Direct control-plane reads/deletion in a deterministic client. Assertions inspect the DELETE consumer path/body and independently read the local registry, paired-device map, deleted-device set, and wipe-pending set after completion. Source order is `settings_page_sync_monitoring.dart:275-303` into `_permanentlyDeleteDeviceRecord` (`:201-223`) followed by `DirectControlPlaneService.deleteDeviceRecord` (`direct_control_plane_service_methods_03.dart:284-316`). It does not claim a remote client wipe acknowledgement or completion. Candidate only; central status unchanged and execution `NOT_RUN`.

## SYS-033.physical_reads_writes candidate (NOT_RUN)

Added `test/runtime_audit_t01c_m03_w1_google_drive_download_artifact_test.dart`, selector `Google Drive download writes the selected remote backup bytes to the chosen file`. It drives the backup UI using an authorized fixture token, responds deterministically to the Drive folder/file listing and media GET, selects the named `.vtb` file, and routes the save picker to an isolated temp path. It then reads the resulting file independently and compares the exact mocked media bytes, while confirming the media request. Source route is `settings_page_backup_widgets.dart:608-665` → `GoogleDriveBackupService.listBackupFiles/downloadBackupFile` → `downloadBinaryFile`. This proves the selected output artifact bytes only; it does not claim restore/import behavior. Worker evidence records a candidate only; execution remains `NOT_RUN` and central status is unchanged.

## SYS-022.concurrency candidate (NOT_RUN)

Added `test/runtime_audit_t01c_m03_w1_direct_pairing_concurrency_test.dart`, selector `Direct pairing UI suppresses a second create while the first request is pending`. It holds the create POST open with a `Completer`, confirms the visible control is disabled during the in-flight action, taps again, then releases the server result and verifies exactly one create request and one persisted code. This is deliberately scoped to overlapping repeated input on the same SettingsPage action, not multiple widgets or server-side serialization. Source control is the button guard at `settings_page_sync_pairing_views.dart:20-25` and `_run` at `settings_page_sync_configuration.dart:323-350`. Worker evidence is a candidate only; central status unchanged, execution `NOT_RUN`.

The `SYS-022.physical_reads_writes` test now uses a file-backed `M03Fixture`: after creating the pairing code, it disposes the SettingsPage and first fixture, reopens the same SQLite file in a fresh `M03Fixture`/AppStore, and independently re-reads the code and expiry. The same bounded witness is proposed for `SYS-022.restart`, scoped to local app/service persistence across that reopen. It does not claim the remote pairing code remains valid or unconsumed after restart. Candidate only; central status unchanged and execution `NOT_RUN`.

## Remaining source blockers inspected

- `SYS-022.retry_idempotency`: `DirectPeerPairingService._newCode` generates a fresh random code for each create call and the create request has no stable request identity (`lib/core/services/direct_peer_pairing_service.dart:58-62,84-111`). There is no indexed replay/idempotency contract to witness, so asserting that a repeated intent must reuse one code would invent behavior.
- `SYS-022.failure_atomicity`: the UI saves `DirectSyncSettings` before the pairing POST and has no rollback when the service returns failure (`lib/features/settings/settings_page_sync_pairing_actions.dart:544-562`). A failure test can expose the partial write but cannot establish atomicity without a contract or app change.
- `SYS-026.failure_atomicity`: local host registry and deleted/pending markers are committed before the optional Direct DELETE request (`lib/features/settings/settings_page_sync_monitoring.dart:201-223,295-299`); no compensation is present when remote deletion fails. A passing atomicity witness requires a cross-service rollback contract or app change.
- `SYS-033.restart`: the download produces a user-selected filesystem artifact (`settings_page_backup_widgets.dart:656-660`; `backup_download_service_stub.dart:28-45`). A test can verify bytes at the selected path, but cannot establish process-restart behavior without an app/process restart checkpoint. No such execution is allowed in this lane.

These are blocker notes for independent review, not acceptance claims or central status changes. Tests remain `NOT_RUN`.

## AUX-052.physical_reads_writes candidate (NOT_RUN)

Added `test/runtime_audit_t01c_m03_w1_assistant_model_refresh_stored_key_test.dart`, selector `provider model refresh reads the saved key and leaves it unchanged`. It writes a fixture Gemini key to the secure-store seam, drives the provider settings refresh without typing a key, captures the exact Gemini models GET/header and selected model, then independently re-reads secure storage and compares the saved key. The UI path is `assistant_provider_settings_page.dart:204-253`; credential access is through `AssistantProviderSettingsService.readApiKey`. This covers the saved credential read, external GET, and UI result while asserting no key mutation. Candidate only; central status unchanged and execution remains `NOT_RUN`.

The `AUX-052.physical_reads_writes` witness now replays the same saved-key model-list GET twice and checks matching URL/method/key, the same selected model, and unchanged secure storage. It is also proposed for `AUX-052.retry_idempotency`, strictly for the read-only provider model-list refresh action; no write idempotency claim is made. The indexed `W=l` applicability field should be independently reconciled because `_refreshModels` source itself only reads a key, performs GET, and updates transient widget state (`assistant_provider_settings_page.dart:204-253`). Candidate only; central status unchanged and execution `NOT_RUN`.

## AUX-052.concurrency candidate (NOT_RUN)

Added `test/runtime_audit_t01c_m03_w1_assistant_model_refresh_concurrency_test.dart`, selector `provider model refresh suppresses overlapping requests while loading`. It holds a deterministic provider-model GET open, verifies the refresh button becomes disabled, taps again, and checks there is still one GET. After releasing the response, it checks the displayed model and unchanged secure credential. This is scoped to overlapping input inside one provider-settings widget; it does not claim cross-widget or provider-service concurrency. Source guard is `_loadingModels` in `assistant_provider_settings_page.dart:204-209` and the button callback guard at `assistant_provider_settings_page.dart:392-400`. Candidate only; central status unchanged and execution `NOT_RUN`.

- `AUX-052.failure_atomicity` and `.restart`: `_refreshModels` reads a saved key, performs a GET, updates transient widget fields, and closes the transport; it has no durable write or application commit stage (`assistant_provider_settings_page.dart:204-253`). There is no transaction to inject/roll back for atomicity, and no durable operation state whose survival can be attributed to this action. The ledger's `W=l` source-applicability field needs owner/architect reconciliation before claiming these axes.

- `SYS-002.calculation`: the selected-section import source parses already serialized `Product`, `Customer`, `Sale`, and other records from JSON (`app_store_backup_recovery_import.dart:27-70`) and applies them; no formula, amount recomputation, rounding, sign, or unit conversion is part of this operation. A fixture can verify copied numeric values, but cannot establish a calculation contract that the import source does not perform. The calculation applicability needs owner/architect reconciliation or a separately indexed calculation route.

## SYS-044 remaining review candidates

The existing `test/runtime_audit_t01c_m03_w1_lan_host_revocation_behavior_test.dart` already exercises the exact loopback Host response. Its `LAN Host revocation reset survives a fresh application store` selector is proposed for `SYS-044.physical_reads_writes`: a file-backed fixture is closed and the same SQLite file is reopened through a fresh AppStore, which independently reads the wiped identity/data/queue. The `LAN Host revocation triggers an isolated client reset and ACK` selector is proposed for `SYS-044.cross_module`: it checks Host response → client recovery → exact Host ACK. These are worker candidates only; no execution or central status change.

`SYS-044.permissions` is not applicable to an end-user actor in the current source seam: `_handleLanAccessResponse` is automatic network handling and calls `factoryResetLocalDevice(enforcePermission: false)` after the Host's wipe command (`lan_sync_service_io_methods_03.dart:181-197`). Requiring a restricted signed-in user to authorize a Host-commanded client wipe would contradict that automatic contract; this pair needs applicability/ownership reconciliation.

## SYS-010.restart candidate (NOT_RUN)

Added a separate selector, `M03 SQL result export remains readable after a fresh app store reopen`, in `test/runtime_audit_t01c_m03_database_test.dart`. It runs the SQL result export to a chosen JSON artifact from a file-backed fixture, disposes the DatabasePage and first AppStore/database, reopens the same SQLite file through a fresh M03Fixture/AppStore, then independently reads the artifact and source table. It checks exact exported row values and the reopened table rows. Candidate only; central status unchanged and execution remains `NOT_RUN`.

The count paragraph near the top is historical for its stated earlier checkpoint. After that paragraph, the architect accepted `SYS-005.permissions`, `SYS-013.permissions`, and `SYS-026.permissions`; use the architect's current ledger for all current totals.

## SYS-013 LAN pairing UI candidate (NOT_RUN)

Added `test/runtime_audit_t01c_m03_w1_lan_pairing_settings_flow_test.dart`, selector `Settings LAN connect claims the Host pairing code and saves client transport state`. It pumps the owning SettingsPage, opens Sync → LAN → Connect to Store, enters the loopback Host address/port and fixed pairing code, and confirms. The isolated Host captures the exact `/pairing/claim` body and serves a fixture-generated unified snapshot manifest and each chunk. Assertions check the claim/snapshot requests, the receiving client identity and token, independently persisted `app_identity_v1`, persisted `LanSyncSettings` client mode/setup/host/port, and active LAN transport. Proposed separately for `SYS-013.normal`, `.physical_reads_writes`, and `.cross_module`, each limited to the same exact UI/transport path. Worker candidates only; central statuses unchanged and execution remains `NOT_RUN`.
