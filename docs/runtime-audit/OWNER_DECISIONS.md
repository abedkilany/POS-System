# Owner decisions needed for T01 closure

These items are recorded for later escalation. Continue every independent source review while they remain open. No stage is closed while any item is unresolved.

## OD-001 — Security reversal evidence and applicability boundary

**Affected scope:** SEC reversal applicability slots and the still-open literal-unknown cells SEC-001.R, SEC-002.R, SEC-004.R–SEC-009.R. SEC-001.T is resolved as partial transaction-boundary evidence. The exact mappings and source-review state remain in `obligations.json` and `SEC_SOURCE_REVIEW.md`.

**Evidence:** user/role create, edit and delete routes persist separate user/role and sync operations. The prior bounded source review found add/update/delete routes but no same-ID rollback that restores the previous record; it deliberately retained `?` because a bounded absence search does not establish that no inverse exists elsewhere. See [Issue #15 comment 7847801642](https://github.com/abedkilany/POS-System/issues/15#issuecomment-7847801642) and the source links attached to the affected cells/functions.

**Decision needed only after further independent review:** define the accepted source boundary for concluding that a security operation has no reversal path. Options are (a) require a wider call-graph and persistence/lifecycle trace before recording an explicit “no same-ID inverse found” disposition, or (b) permit a bounded same-ID owner/method trace to support a partial/no-inverse field classification with its scope stated. This decision must not convert missing evidence into N/A or imply runtime behavior.

**Current state:** OPEN. T01a remains open. Continue other T01a functional groups; do not ask for a decision until independent review work is exhausted.

## OD-002 — Reversal applicability for configuration changes

**Affected scope:** `reversal` applicability for SET-001–SET-022. All 22 slots remain PENDING; no N/A has been used to close this question.

**Evidence:** store profile settings are applied through `updateStoreProfile` and persisted/synchronized; locale/theme and shortcut preferences are persisted through local setters; device/cash-location operations mutate identity/accounting state. The traced operations do not expose a same-operation preimage restore/undo contract. Some settings can be edited again, but that is a new mutation and does not prove reversal of prior business effects or historical documents. See `obligations.json`, `SEC_SOURCE_REVIEW.md` for same-ID criteria, and the SET matrix entries in `matrices.json` for the historical-output scope.

**Decision needed only after independent review:** define whether the reversal axis applies to configuration operations that can be changed again but have no explicit undo/preimage restore path. Options are (a) require a reversal disposition for every persisted setting mutation, with “restore prior value” or “no inverse” supported by source and business policy, or (b) scope reversal to operations with an explicit compensating/undo contract and classify configuration-only operations N/A only when no posted or historical business effects are reversed. No branch is chosen here.

**Current state:** OPEN. SET remains open on these 22 slots. Continue other functional groups; do not ask for a decision until independent review work is exhausted.


## OD-003 — PRD-009 indexed operation scope mismatch

**Question:** Is PRD-009 intended to describe brand replacement/deletion, or should the registry operation be narrowed/replaced?

**Evidence:** The indexed function description is “Replace/delete brand; Catalog settings” and points to the catalog manager. The traced `replaceAndDeleteCatalogItem` source at `lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:379-456` explicitly accepts only `category` and `unit`, and rejects other types; brand add/update exists separately at `:230-252`. The registry contains no evidenced brand deletion route in this bounded trace.

**Options:** (1) identify the intended brand deletion/replace route and its caller; (2) correct the indexed operation to the actually implemented category/unit route(s); (3) classify the row as a non-implemented candidate if that is the registry policy. No option is selected here because the registry's intended scope policy is not established by code. This is a T01a blocker for PRD-009; independent PRD rows continue.


## OD-004 — PRD residual reversal and transaction evidence threshold

**Affected applicability:** the 25 pending PRD reversal slots outside the full PRD-009 scope mismatch handled by OD-003. **Affected scope:** 25 literal-unknown cells: PRD-001.R, PRD-002.R, PRD-004.R, PRD-005.R, PRD-007.R, PRD-008.R, PRD-009.R/T, PRD-010.R, PRD-011.R, PRD-013.R–PRD-016.R, PRD-018.T, PRD-019.T, PRD-020.R, PRD-022.R/T, PRD-023.W/R, PRD-024.R, and PRD-025.R–PRD-027.R. Each has a `REVIEWED_OPEN` cell-level finding in `obligations.json`.

**Evidence:** The pinned bounded review [Issue #15 comment 7847801642](https://github.com/abedkilany/POS-System/issues/15#issuecomment-7847801642) checked the product/catalog/pricing owners, UI callbacks, and delete/reversal paths. It reports no same-ID restore for the R cells, no single evidenced consistent transaction for the T read paths, and no app-owned durable output/spool implementation for PRD-023.W. Paired create/delete and history entries were not treated as inverse operations.

**Decision needed:** confirm whether these bounded source findings may be represented as partial/no-inverse/out-of-boundary field values, or whether a wider source/OS or route trace is required before changing `?`. No option is selected. Absence in the bounded search remains OPEN.

**Current state:** OPEN. Continue all independent T01a groups before escalation.


## OD-005 — BAR shared-widget and grouped-route scope

**Affected scope:** BAR-001.G/I/W/T/D/R and BAR-004.G/R.

**Evidence:** The barcode scanner is a shared widget with callbacks provided by Products, Sales and Purchases callers. The source-only residual review [Issue #15 comment 7847801642](https://github.com/abedkilany/POS-System/issues/15#issuecomment-7847801642) states that one same-ID operation boundary cannot be bounded across those caller contexts. BAR-004 groups product-editor, sale-unit and purchase quick-form callbacks with differing gates; generated values update a controller/draft, not one common persisted operation. Paths and individual findings are in `BAR_SOURCE_REVIEW.md` and `obligations.json`.

**Decision needed:** confirm whether these stable IDs should be decomposed by caller/route for mask review, or whether the current group-level unknowns must remain unresolved until a single common contract can be evidenced. No route is removed or counted twice here.

**Current state:** OPEN. Continue independent groups.


## OD-006 — CSH-006 direct cash-expense function scope

**Question:** Is CSH-006 an independent T01a function when the expense service branch exists but the inspected Cash menu does not expose a separate direct-expense action?

**Evidence:** `cash_page_methods_03.dart` has a `_cashOperationDialog` branch that can dispatch `type == 'cash_expense'` to `CashOperationService.expense`; the inspected popup menu in the same Cash page exposes `cash_deposit`, `cash_withdrawal`, `vault_transfer` and `shift_transfer`, with no `cash_expense` menu item. Registry source link points to the grouped cash dialog rather than a distinct reachable callback.

**Options:** (1) retain CSH-006 as a service-level callable operation and review its direct inputs; (2) map the user-facing route if another caller exposes the branch; (3) revise the indexed function scope according to registry policy. No option is selected here; independent CSH rows continue.


## OD-007 — ACC reversal evidence threshold

**Affected scope:** all 21 pending ACC reversal applicability slots: ACC-001–005, ACC-006, ACC-008–010, and ACC-011–022 except ACC-007. (Exact current IDs/statuses are enumerated in `obligations.json`; this supersedes the earlier 12-cell partial list.)

**Evidence:** The bounded accounting service/UI review [Issue #15 comment 7847797774](https://github.com/abedkilany/POS-System/issues/15#issuecomment-7847797774) found no same-ID inverse/restore for the listed operations. Neighboring account deletion, period close, tax-profile selection, or opposite accounting route was not treated as rollback. Relevant source links are attached to each unknown ledger cell.

**Decision needed:** confirm whether bounded source absence can be represented as partial/no-inverse evidence, or whether a wider call-graph/persistence/lifecycle trace is required before changing `?`. No cell is closed here. Continue independent ACC and later groups.

## OD-008 — Reversal applicability for sales drafts and external-output operations

**Affected scope:** SAL-002/003/004/009/011/014/015/016/017/018 reversal applicability, plus the eight source-reviewed OPEN SAL literal-unknown cells identified in `SAL_SOURCE_REVIEW.md`.

**Evidence:** held-cart operations move a serialized draft between local held storage and the active cart; clear/remove can discard a draft; quick-grid edits have a pre-save cancel snapshot but no same-ID restore after save. Sale settlement and cash refund write financial records with distinct payment/refund paths. Print/share operations invoke platform output whose recipient/spool completion is outside application source. Cell-level findings and exact code links are attached in `obligations.json`.

**Decision needed:** define the accepted reversal-axis boundary for (a) local draft/preferences with partial UI cancel/restore paths, (b) financial settlement/refund records with distinct later financial operations, and (c) external print/share outputs. Options: (1) require evidence of a same-ID preimage/compensating transaction for each operation and record partial/none when absent; or (2) scope the axis to business-posting operations and classify transient UI/preferences or external-output actions N/A when they do not mutate posted business state. No option is assumed here; N/A is not used to hide missing evidence.

**Current state:** OPEN. Continue other T01a groups; do not pause independent reviews.

## OD-009 — Reversal applicability for deleted/cleared purchase drafts

**Affected scope:** PUR-003 draft purchase deletion and PUR-018 workstation cart clear (reversal axis). Source traces: `app_store_purchases_receipt.dart#L369-L430` soft-deletes draft purchase and emits a sync delete; `purchase_workstation_page.dart#L227-L245` clears only the in-memory cart after confirmation.

**Decision needed:** whether the registry reversal axis requires an exact same-ID restore/preimage path, or whether a soft delete / re-entered draft is enough to make reversal applicable. The source shows no same-ID undelete for PUR-003 and no retained cart snapshot for PUR-018. Options: require a same-ID restore/compensating route and keep these cells open unless it is found, or scope reversal to explicit undo/compensation contracts and classify non-restorable delete/clear as N/A only after that scope is adopted.

**Current state:** OPEN. Other purchase function review continues.

## OD-010 — Reversal and external-output evidence for expenses

**Affected scope:** EXP reversal applicability for draft/create/edit/delete, bulk posting, refunds and expense catalog/type/category maintenance; historical OPEN EXP-001.R, EXP-002.R, EXP-003.R, EXP-005.R, EXP-009.R, EXP-013.R–EXP-018.R and output cells EXP-010.W/EXP-011.W.

**Evidence:** draft expense creation/update/deletion has distinct operations but no single same-ID preimage restore; posted expense edit/cancel explicitly reverses operational effects; refunds write separate cash/journal state; expense category/type maintenance updates local catalog settings; statement/individual print invokes external PDF/OS print. Cell-level links and bounded findings are recorded in `obligations.json` and `EXP_SOURCE_REVIEW.md`.

**Decision needed:** define the evidence threshold for exact inverse vs separate compensating operation for expense draft/catalog and refund axes, and for unresolved OS print completion. Options: require same-ID/preimage or transaction-level compensation evidence, recording partial scope when only a separate operation exists; or limit reversal applicability to explicit posted-document compensation and classify non-posted config/draft actions N/A under that agreed scope. Print W needs either an accepted application boundary (request handoff) or remains OPEN until platform output can be observed.

**Current state:** OPEN. Continue independent T01a groups.

## OD-011 — Reversal applicability for inventory policy and count lifecycle

**Affected scope:** INV-001 warehouse create, INV-002 sale warehouse selection, INV-003 costing method, INV-008 expiry batch status, INV-014 count-line reset and INV-017 count-session cancel reversal applicability.

**Evidence:** warehouse/configuration/costing changes persist shared settings or identity used by later documents; expiry status persists inventory batch state; count reset/cancel changes draft-session state. Source links and exact current dispositions remain in `obligations.json` and `INV_SOURCE_REVIEW.md`. Re-entering a value or starting another count is not automatically an exact same-ID inverse.

**Decision needed:** define whether reversal applicability requires an explicit same-ID preimage/restore, a separate compensating operation, or applies only to posted business effects. Options: require and trace exact restore/compensation for every persisted policy/draft mutation; or scope reversal to posted inventory/business effects and set non-posted preferences/drafts N/A only under that agreed scope. No option chosen here.

**Current state:** OPEN. Continue independent inventory and other functional work.

## OD-012 — Manufacturing draft reversibility and output boundaries

- **Open applicability:** MFG-001/002/003/005/006/007/014/015 reversal (8 slots).
- **Evidence:** MFG-001/002/003 BOM create/edit/delete persist through `app_store_manufacturing.dart#L348-L619`; MFG-005/006/007 order start/edit/delete persist through `app_store_manufacturing_order_lifecycle.dart#L4-L178` and `app_store_manufacturing.dart#L620-L682`. BOM deletion is soft-delete and reconciles inventory accounts; order deletion refuses posted/completed/reversed states. These establish persistence and guardrails, but do not establish the accepted business meaning of reversing a pre-posting create/edit/delete operation.
- **Open decisions:** whether the reversal axis applies to each of MFG-001, MFG-002, MFG-003, MFG-005, MFG-006 and MFG-007; and what same-ID restoration or compensating record is required for each. No behavior is assumed.
- **Options requiring owner confirmation:** (A) treat only posted stock/accounting effects as reversal (then draft CRUD reversal cells may be N/A with an approved definition); (B) require undo/restoration semantics for draft CRUD and define the allowed state transitions. This decision affects six T01a applicability cells plus the historical R unknowns for MFG-002/003/006/007.
- MFG-011.R and MFG-012.R were independently resolved N/A from direct print-route evidence: they only read/prepare data and invoke printing. This does not assert external printer delivery.

## OD-013 — Chart-of-accounts reversal meaning

- **Evidence:** RPT-023's indexed chart-of-accounts page contains account create, edit, activate/deactivate and delete handlers (`accounting_page_chart_of_accounts.dart#L68-L460`), backed by local SQLite writes and audit log records (`accounting_service_accounts_settings.dart#L19-L250`). Delete is guarded against system/used accounts; deactivate checks accounting settings. The source shows mutable accounting master data and safeguards, but does not define what the registry's historical `R` means for same-ID restoration versus compensating account state.
- **Open cell:** RPT-023.R remains OPEN pending the accepted reversal evidence threshold. No assumed undo semantics.

## OD-014 — Backup, recovery and reset reversal evidence threshold

- **Open cells:** SYS-001.R through SYS-008.R. These cover external backup/recovery file output, selected-section import/merge, Direct store recovery, client rebuild, business-data reset and local factory reset.
- **Evidence:** `SYS_SOURCE_REVIEW.md` traces the bounded routes. Source shows file save calls, durable import/merge, host snapshot recovery, and destructive reset operations; it does not establish a general reversible/undo policy or whether external artifact deletion, restoring a pre-operation snapshot, or compensating restore qualifies as the registry `R` behavior.
- **Decision choices:** define reversal only for application-owned durable business state (then external-only export cells could be N/A, while imports/resets require isolated restore proof); or require a specific recovery artifact/undo path for every listed destructive/output operation. No option is selected here and no R cell is closed.

## OD-015 — Raw database administration reversal scope

- **Open cells:** SYS-010.R, SYS-011.R, SYS-012.R, SYS-034.R, SYS-035.R, SYS-036.R, SYS-037.R, SYS-038.R and SYS-039.R.
- **Evidence:** `SYS_SOURCE_REVIEW.md` identifies read-only table/query routes, external query export, and local SQL/raw JSON/row/key mutation paths. The mutation handlers check database-admin permission; source does not establish a disposable/isolated profile guard. No database operation was executed.
- **Open point:** define whether `R` applies to read/export observers and, for raw writes, what rollback evidence is acceptable. The source does not prove a generic before-image, transaction or restore path for arbitrary SQL/JSON/key changes. The user’s no-production restriction remains in force; this review did not connect to a production database.

## OD-016 — Sync/device action reversibility and background reset trigger

- **Open cells:** SYS-013.R, SYS-015.R–SYS-020.R, SYS-023.R–SYS-026.R, SYS-043.R and SYS-044.R.
- **Evidence:** `SYS_SOURCE_REVIEW.md` traces pairing, sync, host transfer, token/code, queue clearing, device administration, trace clearing and LAN revocation reset routes. They mutate local/remote configuration, pending queues, device records, trace data, or can trigger a local factory reset from a remote response.
- **Decision needed:** define accepted rollback/recovery evidence for a transport/host transition, pending queue clear, device delete/permanent delete, trace clear and automatic revocation reset. The source does not establish that one generic reversal policy applies. No action was exercised.

## OD-017 — Backup scheduling, credential and Drive artifact reversal

- **Open cells:** SYS-027.R, SYS-028.R, SYS-029.R, SYS-030.R, SYS-031.R, SYS-032.R, SYS-033.R, SYS-041.R and SYS-042.R.
- **Evidence:** `SYS_SOURCE_REVIEW.md` traces local backup scheduling/file generation, Drive configuration/auth/connect/disconnect/upload/download, credential import and clipboard link output. These have different persistence owners (local settings, secrets, filesystem, Drive, clipboard).
- **Decision needed:** define whether reversal means restoring local settings/credentials, deleting generated artifacts, undoing an external Drive artifact, or restoring business data. Source does not prove these consequences were undone. No credential, Drive, file or clipboard operation was performed.

## OD-018 — Cost repair and cash migration recovery evidence

- **Open cells:** AUX-015.R and AUX-018.R (plus the cost-repair residual dimensions AUX-015.D/I/T/W and migration residuals AUX-018.D/I/T/W).
- **Evidence:** `AUX_SOURCE_REVIEW.md` traces product-cost repair through batch repair, product cost rebuild, inventory-account reconciliation and possible revaluation journals; Cash Phase 7 is a confirmed maintenance migration creating/reconciling cash/payment/journal-related state. No operation was run.
- **Decision needed:** approve the intended repair/migration acceptance data and whether rollback, repeat execution, or compensating recovery is required before classifying R. The source identifies implementation steps but cannot invent the expected business result or allowed migration recovery policy.


## OD-019 — Assistant, subscriber, sync and update external-state reversibility

- **Open cells:** AUX-019.R/T, AUX-020.R/T/W, AUX-021.R–AUX-027.R, AUX-029.R, AUX-030.D/G/I/R/T/W, AUX-034.R/T/W and AUX-040.R/AUX-041.R.
- **Evidence:** `AUX_SOURCE_REVIEW.md` traces provider configuration and attachments, platform subscriber operations, automatic sync/backup, Direct supplier trace, updater installation and technical log deletion. Some state is local conversation/configuration, some remote platform/peer state, some external artifacts.
- **Decision needed:** define accepted reversal/recovery evidence per state owner (local conversation/config, provider/platform account, sync queue/peer, installer, technical logs). No single compensating behavior is assumed.

## OD-020 — Startup migration and background recovery lifecycle policy

- **Open cells:** AUX-061/062/063/064.R, AUX-065.R–AUX-066.R, AUX-068.R–AUX-070.R, AUX-071.R–AUX-076.R, AUX-077.R/T, AUX-078.R/T, AUX-079.R, AUX-080.R/T, AUX-081.R, AUX-082.R and AUX-083.R.
- **Evidence:** `AUX_SOURCE_REVIEW.md` traces startup account/inventory/cost migrations, deferred snapshot/outbox repair, sync compaction/ACK settlement, device registry adoption, entitlement polling, secure-secret migration, manufacturing repair and report cache rebuild. Their state owners and trigger timing differ.
- **Decision needed:** agree whether recovery evidence is operation-specific (migration version/compensating migration, queue rebuild, restored snapshot, secure-secret migration, cache rebuild) or a shared `R` criterion. Source review records each trigger and write boundary but does not assert the policy or execute these background paths.

## OD-021 — Sync scope for accounting datasets outside the snapshot map

**Affected applicability:** `ACC-011.sync`, `ACC-012.sync`, `ACC-013.sync`, `ACC-015.sync`, `ACC-017.sync`, `ACC-018.sync`, `ACC-019.sync`, `ACC-021.sync`, and `ACC-022.sync`.

**Evidence:** cheque create/settle/bounce persist to the `cheques` table (`accounting_service_cash_transfers.dart#L448-L570`); fixed asset/depreciation paths persist fixed-asset and depreciation records (`accounting_service_fixed_assets.dart#L3-L455`); cost-center/branch master data persists through `accounting_service_accounting_helpers.dart#L3-L31`. The inspected cash/accounting unified snapshot section and SQLite table map (`unified_snapshot.dart#L140-L160`; `local_database_service.dart#L101-L143`) do not list these tables, and the bounded sync/snapshot source search found no alternate mapping. Current code evidence does not establish product intent for cross-device visibility.

**Decision needed:** (1) confirm these accounting datasets must synchronize, making missing mapping a T01c implementation gap; or (2) confirm they are intentionally device-local and authorize N/A for the sync axis. No option is assumed. Their sync applicability remains PENDING; no app code is changed.

## OD-022 — Reversal scope for customer, supplier, quotation and delivery operations

**Affected applicability:** CUS-001/002/004–008 reversal; SUP-001/002/004–006 reversal; QUO-001–006 reversal; DLV-001–004 reversal. **Affected literal unknowns:** all individually listed CUS (11), SUP (8), QUO (5), and DLV (5) cells in `obligations.json` that remain OPEN under their function-specific evidence records.

**Evidence:** customer/supplier records and balance views have separate create/edit/soft-delete/statement paths; quotation operations include durable create/convert/delete and transient draft line actions; delivery notes include durable create/edit/confirm/cancel/delete and output. Source reviews are in `CUS_SOURCE_REVIEW.md`, `SUP_SOURCE_REVIEW.md`, `QUO_SOURCE_REVIEW.md`, and `DLV_SOURCE_REVIEW.md`; each unknown cell carries its own linked route. A nearby create/delete pair or a separate payment/return action does not establish a same-ID inverse.

**Decision needed:** define whether reversal applicability applies to all persisted master/document mutations, only posted financial/inventory effects, or explicit same-ID undo/compensation routes; define how draft-only and report/output operations are scoped. No option is inferred; all listed reversal cells remain PENDING and unknown cells remain OPEN.


## Owner authorization addendum — 2026-01-08

The owner approved the six policies supplied in the 2026-01-08 execution directive. They supersede each prior “decision needed” option below. This is a policy resolution only; individual applicability and unknown-cell dispositions remain separately recorded in `obligations.json`.

| Approved policy | Owner decisions resolved | Application to affected scope |
|---|---|---|
| 01 Evidence/classification | OD-001, OD-002, OD-004, OD-007, OD-008, OD-009, OD-010, OD-011, OD-012, OD-013, OD-014, OD-015, OD-016, OD-017, OD-018, OD-019, OD-020, OD-022 | Accept direct source and bounded call/storage evidence; allow individually scoped PARTIAL; distinguish current behavior, required behavior, and gaps. No runtime correctness is inferred. Each residual cell is resolved individually with its evidence links. |
| 02 Missing/unreachable functions | OD-003, OD-006 | Preserve PRD-009 and CSH-006 F-IDs. PRD-009 maps to the source-backed category/unit service/API operation; no brand replacement UI route is proven in the bounded search and this remains a documented implementation/coverage gap. CSH-006 maps to the callable cash-expense service branch; the inspected menu has no direct UI action. |
| 03 Shared/grouped functions | OD-005 | Preserve BAR-001/BAR-004 IDs and use caller/route/context coverage subpaths; no function count inflation. |
| 04 Application/external boundary | OD-010, OD-012, OD-017, OD-019, OD-021 | App responsibility ends at payload preparation/validation, dispatch, and response/failure handling. External delivery remains a T01c gap. Applies to print/export/share, Drive, clipboard, OS, API, update, and sync routes. |
| 05 Reversal/recovery | OD-001, OD-002, OD-004, OD-007–OD-020, OD-022 | Posted financial/inventory operations require safe compensation/reversal; draft/configuration/output routes are classified by their state effects; data migration/repair/recovery, sensitive deletion, and sync/device recovery are assessed under the specified policy. Missing implementations are gaps, never N/A. |
| 06 Accounting synchronization | OD-021 | Cheques, fixed assets, depreciation, cost centers, branches, and related accounting data are REQUIRED to sync among authorized devices inside the same company. Missing snapshot/sync/delivery contracts are recorded as gaps. |

**Resolution status:** OD-001 through OD-022 are `RESOLVED_POLICY`; their affected applicability and residual cells are individually dispositioned in the canonical obligation ledger. Residual implementation/coverage gaps do not reopen the policy decisions.
