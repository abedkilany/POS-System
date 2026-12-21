# SYS source review notes (T01a, batch 1)

Evidence target: baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. This batch covers SYS-001–008 only; other SYS functions remain queued.

- **SYS-001 backup export:** the application serializes/encrypts the business backup and the settings route saves it as a file (`app_store_backup.dart#L23-L100`, `settings_page_backup.dart#L4-L33`). It reads multiple business domains and has file/cancel/empty/error boundaries. The route does not mutate current business state or run sync. External file existence/retention is not established after the platform save call; SYS-001.R stays OPEN.
- **SYS-002 selected-section import:** settings authorizes the sensitive restore action, picks JSON/VTB bytes, decrypts, inspects, requires selected sections, imports them, publishes an imported snapshot to Direct when applicable and runs a health check (`settings_page_backup.dart#L35-L119`). The import implementation maps supplied sections into durable store state (`app_store_backup_recovery_import.dart#L4-L180`). Parse/selection/key failures and partial-write consistency apply. No behavior is treated as passed; SYS-002.R stays OPEN.
- **SYS-003 merge backup:** `mergeBackupJson` is a real recovery-domain service method used by the app-store forwarding boundary. It merges entities/sync changes from serialized data (`app_store_backup_recovery_merge.dart#L77-L260`). The registry notes no distinct UI action; scope is service/import integration, not a separate user-visible merge button. SYS-003.R remains OPEN.
- **SYS-004 recovery identity export:** the route exports a recovery file containing identity/recovery data and invokes a platform save dialog (`recovery_file_service.dart#L16-L90`, `settings_page_backup.dart#L122-L190`). This is an external artifact route, not a business-state mutation. OS save completion is not inferred. SYS-004.R remains OPEN.
- **SYS-005 recover existing data via Direct:** the route branches on host identity and permissions, then enters existing data/identity recovery paths (`settings_page_backup.dart#L197-L430`). It has online/account/session and identity prerequisites. It can restore/publish store data, so actor, external service and persistence boundaries apply. Production calls were not made. SYS-005.R remains OPEN.
- **SYS-006 rebuild client from host:** unified sync orchestration pushes pending changes, pulls authoritative changes and may rebuild from host snapshot after selected pull failures (`unified_sync_orchestration.dart#L30-L125`). This is cross-module synchronization and can replace local state; retry, atomicity, restart and recovery behavior remain unexecuted. SYS-006.R remains OPEN.
- **SYS-007 reset business data / SYS-008 factory reset local device:** their recovery-domain methods are distinct reset scopes (`app_store_domains_recovery.dart#L86-L105`); settings exposes data reset and factory-reset safeguards (`settings_page_data_actions.dart#L136-L220`, `#L338-L355`; `settings_page_backup.dart#L437-L511`). Both are destructive persistent operations. Authorization, preconditions, failure scope, restart and recovery evidence apply. They must be evaluated only on isolated fixtures. No data was reset. SYS-007.R and SYS-008.R remain OPEN.

No unknown cell was resolved in this batch: export/recovery artifacts and destructive recovery/reset need field-specific evidence, and no broader recovery decision is inferred. Later SYS groups continue separately.

## SYS-009–012 and SYS-034–039 — database tools batch

- **SYS-009/034/035:** parent database route, table browsing and read-only SQL query are observer paths. They load the local admin entries or execute query mode; invalid SQL/selection and empty-result boundaries apply. No durable business mutation occurs in the bounded read-only actions.
- **SYS-010:** SQL result export converts the selected result rows to JSON/CSV/XLSX and invokes the result-export service (`database_page_methods_02.dart#L230-L305`). It is external output, not an application business write; OS save completion is not established.
- **SYS-011/012/036/037/038/039:** row/cell edit, selected-row delete, SQL write mode, add record, raw JSON write and key/row deletion are persistent local database administration paths (`database_page_methods_01.dart#L51-L85`, `database_page_methods_02.dart#L354-L475`, `database_page_methods_03.dart#L39-L279`). They check `canManageDatabase`; raw writes also request mutation authorization, audit the operation and refresh runtime data. SQL/JSON validation, row selection, persistence, failure and restart boundaries apply. The source does **not** show an isolated-profile guard in these indexed handlers, so prior “isolated admin only” descriptions were removed. No such operation was invoked. Direct raw changes may bypass domain sync hooks; sync is N/A for the bounded direct-write route.

All ten functions were reviewed for this batch. Their R unknowns remain open; there is no accepted generic rollback/undo contract for arbitrary SQL, raw JSON or record/key changes. Production data was not accessed.

## SYS-013–026, SYS-040, SYS-043–044 — sync, pairing and device administration batch

- **SYS-013/014:** LAN and Direct client pairing enter settings/pairing flows and change connection/identity configuration. The review follows local configuration and request boundaries only; no peer or control-plane request was made.
- **SYS-015/016/017:** sync-now and connection-test routes were distinguished from the automatic retry controller. SYS-017 is background retry behavior; the registry wording now records that no separate manual retry route was established. Network success and replay safety are not inferred.
- **SYS-018–020:** host-transfer request, approval and activation are distinct state transitions in pairing actions. Permission, transition and external control-plane outcomes remain review obligations.
- **SYS-021/022:** LAN token and Direct pairing-code generation are bounded pairing artifacts. Their external/device acceptance was not exercised.
- **SYS-023:** clearing invalid pending changes is a local queue mutation. The accepted reversion/recovery meaning remains open.
- **SYS-024–026:** device suspend/resume, delete and permanent-delete routes call device administration paths and refresh monitoring state. Remote device effects were not requested.
- **SYS-040:** sync configuration save has local configuration/transport boundary. Host/client variants are distinct settings behavior.
- **SYS-043:** clearing synchronization trace deletes diagnostic trace state; it is not an application business-data sync operation. The prior R unknown remains unresolved.
- **SYS-044:** LAN revocation response can request reset, send acknowledgement and call local factory reset with permission enforcement disabled (`lan_sync_service_io_methods_03.dart#L176-L207`). This is a background destructive trigger, not an interactive action. It was not invoked and must only be assessed in disposable fixtures.

All listed functions were source-reviewed for this batch, with per-cell links in `obligations.json`. Reversal/unknown cells remain open where the source does not establish a bounded undo or restoration contract. No sync, host-transfer, pairing, device-admin or revocation action was executed.

## SYS-027–033 and SYS-041–042 — backup settings and Drive batch

- **SYS-027/028:** local backup schedule/location settings are saved separately from the “backup now” file creation path (`local_auto_backup_service_io.dart#L76-L190`). Manual/automatic schedule input, local file creation, daily de-duplication and retention logic are in source; no backup was created.
- **SYS-029/030/031:** Drive schedule settings, authorization/connect and disconnect have separate local settings/credential paths (`google_drive_backup_service_split_02.dart#L37-L238`). They involve account authorization and secret/config persistence; no external account request occurred.
- **SYS-032/033:** Drive backup upload and backup-file list/download are distinct remote artifact routes (`#L363-L562`). They do not restore application data in this bounded operation. Network upload/download and file completion were not exercised.
- **SYS-041/042:** credential configuration import updates backup configuration; copying the Drive folder link is a clipboard output route (`settings_page_backup_widgets.dart#L521-L608`). The clipboard result was not observed.

All nine functions were reviewed. Their nine historical R cells remain OPEN: artifact cleanup, credential rollback and remote backup restore are not interchangeable and no source-only evidence establishes a universal reversal result. No Google Drive account, credential, local file or clipboard was accessed.

## Residual evidence sweep

Resolved `calculation=N/A` for SYS-005, SYS-006, SYS-011, SYS-012 and SYS-036–039. Their bounded recovery/SQL/row/key routes parse or persist state and do not calculate business amounts. The database write/R cells remain open under OD-015.
