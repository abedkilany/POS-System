# AUX source review notes (T01a, batch 1)

Evidence target: baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. This note covers AUX-001–018 only; remaining AUX IDs are queued separately.

- **AUX-001/003:** maintenance health and business-data integrity checks read SQLite/business state and aggregate checks (`phase10_health_service.dart#L70-L346`). No repair is performed by the read/check route. Health calculations and cross-domain reads apply; execution remains NOT_RUN.
- **AUX-002:** update check/download/install/cancel have distinct request/download/install routes (`settings_page_update_widgets.dart#L85-L229`). They involve remote release metadata, external package/file output and restart/install state. No request, download, cancel or install was performed.
- **AUX-004:** snapshot lifecycle conditionally cleans eligible soft-deleted data after snapshot application (`unified_snapshot_lifecycle.dart#L24-L49`). It is a background write; exact retention and restore/reversal scope remains open.
- **AUX-005/006/007:** assistant question sends a provider request and persists conversation state; start/reopen reads or creates conversation state; PDF/Excel export reads a response/report and invokes external output (`assistant_chat_page_split_02.dart#L101-L550`). Provider output and file delivery are not asserted.
- **AUX-008:** store account dashboard displays cached/remote account and subscription status (`store_account_dashboard_page.dart#L1-L310`). No account mutation occurs in this view. Actor-specific field visibility, offline/expiry fallback and timing edges remain OPEN in individual unknown records.
- **AUX-009:** subscriber edit/delete/password-reset are separate platform-admin actions in the subscribers page (`admin_subscribers_page_split_01.dart#L122-L479`). No platform request or mutation was made.
- **AUX-010–012:** startup initialization, automatic sync and automatic backup are separate lifecycle hooks (`app_split_01.dart#L96-L168`, `unified_auto_sync_controller.dart#L373-L425`, local/Drive backup services). Startup migrations, background transport and due-backup conditions remain non-executed.
- **AUX-013/014:** checkpoint creation writes and verifies a local recovery artifact; verification reads the latest backup and records verification/audit status (`disaster_recovery_service_io.dart#L82-L160`). No backup was created or verified.
- **AUX-015:** product-cost repair reads inventory/cost closure, may repair batches, rebuild product costs, post revaluation and reconcile inventory accounts (`product_cost_repair_service.dart#L47-L230`). This affects inventory valuation and accounting. All resulting arithmetic, transaction outcomes and recovery semantics remain unexecuted.
- **AUX-016:** recovery readiness displays checks and status from maintenance services (`maintenance_page_split_02.dart#L209-L260`); it is a bounded observer.
- **AUX-017:** diagnostic report export builds an external report artifact (`maintenance_page_split_02.dart#L389-L423`). AUX-017.R was resolved N/A because no business state is mutated by the route; file delivery remains outside evidence.
- **AUX-018:** Cash Phase 7 migration is explicitly confirmed in maintenance and calls migration service (`maintenance_page_split_02.dart#L428-L453`, `maintenance_service.dart#L115-L180`). It creates/reconciles cash/payment/journal-related rows; migration calculation, persistence and failure boundaries apply. No migration was run.

## Individual historical unknown review

AUX-001.G, AUX-008.D/G/I/R/T/W, AUX-010.R/T, AUX-004.R, AUX-005.R, AUX-013.R, AUX-015.D/I/R/T/W and AUX-018.D/I/R/T/W were individually reviewed and remain OPEN with cell-level findings/evidence in `obligations.json`. AUX-001.R, AUX-003.R and AUX-017.R were resolved N/A from their bounded check/read/output routes. No health check, update, assistant request, account query, startup, sync, backup, cost repair or cash migration was executed.

## AUX-019–044 — assistant, platform admin, background, update and diagnostics batch

- **AUX-019/020:** provider configuration and chat attachment are user-triggered assistant state flows (`assistant_chat_page_split_02.dart#L249-L285`). Provider configuration and attachment parsing/persistence are separate from sending a question. No credentials/provider/file picker were used.
- **AUX-021–023/028:** subscriber edit/delete/reset and register view are platform-admin API-backed operations (`admin_subscribers_page_split_01.dart#L122-L591`). Mutations and read-only register view are distinct; no platform call was made.
- **AUX-024/025/029:** automatic LAN/Direct sync and startup accounting-sync recovery are background paths (`unified_auto_sync_controller.dart#L373-L425`, `app_split_01.dart#L125-L137`). They can send/pull or reconcile durable queues. No sync ran.
- **AUX-026/027:** automatic local/Drive backup due checks run after login (`app_split_01.dart#L143-L166`). They may create external backup artifacts; none was created.
- **AUX-030:** supplier Direct sync trace is observed/copied after supplier save (`suppliers_page.dart#L545-L612`). The supplier save and trace observer are not the same operation; the external trace contents are not asserted.
- **AUX-031–035:** update check, package download, cancel, install and selected Windows-installer download are separate paths (`settings_page_update_widgets.dart#L85-L245`, `login_gate_page_methods_02.dart#L328-L360`). No request, download, cancellation or installer launch occurred.
- **AUX-036–042:** diagnostic log view/copy/download/delete/clear and audit-chain verification are individually scoped (`diagnostics_page.dart#L106-L207`, `#L706-L725`). Log deletion is a write; integrity verification is an observer. No logs were queried, copied, exported or deleted.
- **AUX-043/044:** startup timing report copy and save are output paths (`diagnostics_page.dart#L489-L499`). Neither changes business state; clipboard/file output was not invoked.

Forty-seven historical residual cells in this slice were individually reviewed. AUX-028.R, AUX-031/032/033/035/036/037/038/039/042/043/044.R were resolved N/A from bounded view/check/download/copy routes (12 cells); provider, attachment, subscriber, sync/backup, supplier trace, update install and diagnostic log-delete reversibility cells remain OPEN with per-cell findings. No external service, sync, backup, update or diagnostics action was exercised.

## AUX-045–060 — assistant history and shell lifecycle batch

- **AUX-045–049:** start/reopen, rename/delete saved conversation and retry exchange map to distinct conversation-history methods and UI actions (`assistant_chat_page_split_02.dart#L193-L418`, `assistant_chat_history_dialog.dart#L100-L150`). Retry reuses an exchange ID; persistence/replay and failure boundaries apply. No conversation was created or modified.
- **AUX-050/051:** assistant report PDF/Excel routes build export content and invoke file/report output (`assistant_chat_page_split_02.dart#L471-L520`). Numerical/content assertions remain unverified; output completion is not inferred.
- **AUX-052–054:** provider model refresh, API-key removal and business-data sharing consent are distinct settings operations (`assistant_provider_settings_page.dart#L204-L300`). Remote model-list request and local setting/secret writes were not exercised.
- **AUX-055–058:** shell refresh, automatic update check, periodic host status refresh and graceful shutdown are separately triggered (`app_split_02.dart#L172-L210`, `settings_page_update_widgets.dart#L85-L143`, `settings_page_sync.dart#L105-L107`, `app_split_01.dart#L262-L304`). Shutdown drains runtime/storage work before SQLite close; app lifecycle was not invoked.
- **AUX-059/060:** stale sync-queue recovery and accounting mutation outbox recovery are distinct background persistence paths (`app_store_sync_apply_queue_recovery.dart#L224-L260`, `app_store_persistence_sync_core_outbox.dart#L184-L240`). They can alter queue state; no queue processing was triggered.

Forty-one unknown cells in this batch were individually reviewed. Six read/output-only R cells (AUX-050.R, AUX-051.R, AUX-052.R, AUX-056.R, AUX-057.R and AUX-058.R) were resolved N/A; other cells remain OPEN with individual findings. Provider settings, conversation history, shutdown and sync queue changes were not exercised.
