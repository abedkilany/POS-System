# T01a / T01b progress

## Latest checkpoint: baseline reconciled

- Confirmed GitHub branch `audit/test-registry-v1` at `e45862fb6699d1ad539bdd2dcd3030cbc6e81ede`; checked out that exact HEAD locally.
- Registry's pinned source baseline remains `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Recomputed counts with `tool/runtime_audit_inventory.py`; complete output is in `INVENTORY.txt`.
- Ran the existing static validator: `STRUCTURAL_OK: 383 functions, 67 risks, 0 without mapped cases; execution not assessed`.
- No function, applicability, unknown-cell, legacy-case, or authored-case decision has been certified in this batch. This batch establishes a reproducible baseline and the resumption protocol.
- T01a status: OPEN. T01b status: NOT STARTED (gated on T01a closure). T01c: EXCLUDED.
- No application or test file was changed. No tests, analyzer, build, app, or Actions were run.

Next: review SEC-001 onward by functional group, including its 9 unknown cells, against the baseline source and direct dependencies. Record any source-insufficient policy dependency without blocking other groups.

## Follow-up: SEC evidence assessment started

- Examined SEC group registry descriptions, source links, mask positions, and the matching final residual-source note. The group has 14 functions and 9 unknown cells; none was certified in this assessment.
- The source note originally covered SEC-001.T/R and SEC-002.R / SEC-004.R–SEC-009.R; it reports a bounded search with no same-ID rollback/restore and deliberately retained `?` because absence evidence was not exhaustive. SEC-001.T was later resolved as partial transaction-boundary evidence; the R cells remain open. See `DECISIONS.md` for scope and the eventual owner-policy choice.
- SEC remains `IN_PROGRESS`; no source review status was changed. Continue SEC and all independent T01a work.

- Added `SEC_SOURCE_REVIEW.md` with bounded source observations for SEC-001–SEC-014. This is evidence capture only; the SEC applicability axes and its nine unknown cells remain unadjudicated.

## SEC cross-module applicability batch

- Reviewed SEC cross-boundary paths against the pinned code and changed 13 `cross_module` applicability slots from `PENDING` to `REQUIRED`, with per-function reasons and exact source links in `obligations.json`.
- SEC-011 was already `REQUIRED`; it was checked and left unchanged.
- Recount: applicability moved from 1,934 REQUIRED / 71 N/A / 2,591 PENDING to 1,947 REQUIRED / 71 N/A / 2,578 PENDING. The 331 unknown cells remain OPEN. SEC remains in progress.
- No runtime/test outcome was inferred; all test review and execution statuses are unchanged.

- Additional SEC batch: resolved nine `invalid_boundary` slots. Seven are REQUIRED from explicit input/identifier/state validation; SEC-003 and SEC-014 are N/A because their bounded commands accept no user-supplied payload, with remote failure separately in scope. Recount: 1,954 REQUIRED / 73 N/A / 2,569 PENDING. SEC unknown cells remain 331 globally.

- Additional SEC stateful-path batch: resolved 42 slots as REQUIRED: retry/idempotency 13, concurrency 13, failure atomicity 12, restart 4. The reasons are limited to applicability from source-visible writes, shared state and multi-step boundaries. Recount: 1,996 REQUIRED / 73 N/A / 2,527 PENDING. The 331 unknown cells remain OPEN; all cases remain pending and not run.

- SEC sync-axis batch: six `REQUIRED` decisions for direct user/role sync-change writers; six scoped `N/A` decisions for bootstrap/auth/session/reset/registration paths that do not dispatch application data sync. SEC-011 and SEC-014 were already REQUIRED. Recount: 2,002 REQUIRED / 79 N/A / 2,515 PENDING. SEC still has 14 pending reversal-axis cells, including its nine literal-unknown entries.

- SEC has no remaining PENDING applicability except 14 reversal-axis cells; its 9 literal-unknown cells remain unresolved. Logged OD-001 in `OWNER_DECISIONS.md` and moved to the independent SET group.

- Individual unknown-cell resolution: SEC-001.T is now recorded RESOLVED as `p` (partial explicit transaction-boundary evidence) with source links. The setup method writes identity before an authoritative transaction, roles/users and default seeding inside it, then applies session state after it; the resolution explicitly leaves whole-operation atomicity/recovery/concurrency unclaimed. Ledger now has 330 OPEN and 1 resolved cell.

## SET sync-axis batch

- Source-reviewed the 22 SET sync slots. Sixteen are REQUIRED from explicit identity/profile/accounting sync-record paths. Six are N/A for bounded local presentation/shortcut/feedback preference or sound-output operations with no application data-sync dispatch.
- Recount: 2,018 REQUIRED / 85 N/A / 2,493 PENDING; 330 unknown cells remain OPEN and one is resolved partial. SET remains in progress; its SET-001.R and SET-001.T unknowns remain open.

- SET cross-module batch: all 22 slots are now REQUIRED, with per-function source paths and the shared consumer/service boundary stated in `obligations.json`. Combined with SET sync-axis review, 44 SET applicability slots have source-backed dispositions. Recount: 2,040 REQUIRED / 85 N/A / 2,471 PENDING; 330 unknown cells remain open and one partial cell is resolved.

- SET stateful axes: resolved 48 applicability slots across retry/idempotency, concurrency, and failure atomicity (15 persistent-setting actions require each axis; SET-021 has scoped output-only applicability decisions). Resolved SET-021 restart as N/A because this operation emits output and persists no state. Recount: 2,086 REQUIRED / 88 N/A / 2,422 PENDING. SET reversal remains open across 22 functions; SET-001.R/T remain open.

- SET has 22 remaining `reversal` applicability slots; logged OD-002 rather than assigning N/A without an axis contract. The other SET axes are disposed. Moved to independent PRD work.


## T01A-PRD sync applicability batch

Reviewed the sync write boundaries for product/catalog/pricing/supplier-price paths from the pinned code and recorded 14 REQUIRED applicability decisions with row-level source links. Thirteen rows whose sync scope was not established by the inspected path were left unchanged. All 25 PRD unknown cells remain OPEN. This is a partial applicability batch, not group completion. The static validator and inventory are run before commit; no tests or app tooling are run.


## T01A-PRD cross-module applicability batch

Resolved 14 `cross_module` slots as REQUIRED where source shows distinct product/catalog/pricing/supplier-price state boundaries. PRD-009 was held open because the indexed brand replacement/deletion operation does not match the traced handler's category/unit type guard. Static registry validation remains structural only; applicability and unknown cells remain incomplete.


## T01A-PRD calculation applicability batch

Recorded source-backed calculation applicability for 23 PRD rows: 8 REQUIRED for price/stock/conversion transformations and 15 N/A for bounded operations with no numeric transformation. PRD-019, PRD-022 and PRD-025 were left pending pending exact calculation/data-lineage trace. This remains a partial group review.


## T01A-PRD invalid-boundary applicability batch

Resolved 16 pending PRD invalid-boundary slots as REQUIRED from direct field, identifier, range, supported-type, replacement, and malformed-storage guards. PRD-022 remains open pending route/function-scope trace. No test execution or coverage claim is made.


## T01A-PRD retry and concurrency applicability batch

Recorded retry/idempotency applicability for 24 rows (22 REQUIRED, two read-only N/A) and concurrency applicability for 25 rows as REQUIRED based on shared state/read boundaries. PRD-009 and PRD-022 remained pending because their operation scopes are not established. No runtime conclusions are implied.


## T01A-PRD failure-atomicity applicability batch

Resolved 22 pending rows (19 REQUIRED, three N/A) based on direct multi-step persistence versus read/draft boundaries. PRD-023 output failure scope, PRD-009 indexed source mismatch, and PRD-022 direct-route uncertainty remain pending. No claim of rollback or atomic behavior is made.


## T01A-PRD cross-module, restart and sync follow-up

Resolved remaining traced cross-module boundaries, four restart applicability slots, and seven sync applicability slots (three REQUIRED, four N/A). Product-price sync for PRD-013–017 remains pending because its outbound synchronization path was not established by the direct writer trace. PRD-009 and PRD-022 remain scope blockers; no stage closure is claimed.


## T01A-PRD unknown-cell batch

Re-read Issue #15 comment 7847801642 through the connected GitHub repository tool. Its 25 PRD cells were individually reconciled against the ledger and each marked `REVIEWED_OPEN` with a field-specific finding and evidence. None was forced closed: R lacks an evidenced same-ID inverse, T lacks a route-wide transaction boundary, and PRD-023.W crosses the external print/spool boundary. OD-004 records the evidence threshold question; work continues in BAR and later independent groups.


## T01A-BAR source and applicability batch

Reviewed BAR-002 through BAR-005 against direct source. Applicability was adjudicated for label print/persistence, batch barcode generation, draft barcode generation, and clipboard output. All 11 literal-unknown BAR cells are individually `REVIEWED_OPEN`; BAR-001 shared caller scope and BAR-004 grouped caller scope remain under OD-005. Continue with QUO.


## T01A-QUO source and applicability batch

Reviewed six quotation operations through UI, commerce domain and persistence. Recorded source-backed create/convert/delete/print/draft applicability. All five literal-unknown cells were individually reviewed and remain `REVIEWED_OPEN`; print spool/transaction and no-inverse evidence do not close them. Continue with DLV.


## T01A-DLV source and applicability batch

Reviewed all four delivery-note operations through UI, commerce and data owners. Recorded source-backed create/deliver/delete/print applicability. All five literal-unknown cells were individually reviewed and remain `REVIEWED_OPEN` under OD-004. Continue with CUS.


## T01A-CUS source and applicability batch

Reviewed customer CRUD, unallocated and invoice-allocated receipts, ledger/balance view, statements and unpaid-account output. The two receipt paths were traced through PaymentVoucherService SQLite transaction, allocation, accounting and optional cash effects. All 11 literal-unknown cells were individually marked `REVIEWED_OPEN`; exact observer/print boundaries are not certified. Continue with SUP.


## T01A-SUP source and applicability batch

Reviewed supplier CRUD, supplier account payment, shared ledger and statement flows. Supplier payment was traced through PaymentVoucherService and SQLite transaction/accounting/cash effects. Eight unknown cells were individually reviewed and remain `REVIEWED_OPEN`; observer/output boundary uncertainty is documented. Continue with CSH.


## T01A-CSH source and applicability batch

Reviewed drawer open/close, deposit, withdrawal, transfer, cash reversal and ledger/report/receipt views. The page loader's legacy cash-ledger backfill was traced, so view paths were not classified as immutable from SELECT behavior alone. All 11 unknown cells are `REVIEWED_OPEN`; CSH-006's service branch/UI reachability mismatch is recorded as OD-006. Continue with ACC.


## T01A-ACC account master batch

Reviewed ACC-001–005 account create/edit/activate/delete and role configuration through UI and accounting SQLite services. Twelve ACC unknown cells were individually marked `REVIEWED_OPEN` from the historical bounded inverse review; none was resolved. OD-007 records the evidence threshold. ACC-006–022 remain active work.

## 2026-01-08 — ACC journal/cash/cheque batch

Reviewed ACC-006–013 against direct accounting UI/service paths. Added 24 evidence-backed applicability dispositions (18 REQUIRED, 6 N/A) for journal, cash-location, opening-balance, payment-account and cheque operations. Manual journal edit's explicit reversal pipeline was marked applicable; this is not a claim that reversal behavior has passed. Rebuilt inventory and ran the static registry validator: `STRUCTURAL_OK: 383 functions, 67 risks, 0 without mapped cases; 330 unknown cells open; execution not assessed`. Live applicability totals: REQUIRED 2,409; N/A 159; PENDING 2,028. ACC reversal/sync and other uncertain boundaries remain pending. No application or test files changed; no tests, analyzer, build, app, or Actions ran.

## 2026-01-08 — ACC periods/assets/settings batch

Reviewed ACC-014–022 source routes. Added 36 evidence-backed applicability dispositions, including explicit close-period balance validation, tax-setting persistence/consumption, fixed-asset acquisition and depreciation journaling, and cost center/branch master-data scope. The 12 unknown cells remain open under OD-007. Inventory and structural validation are being refreshed from live registry records; no runtime execution is represented.

## 2026-01-08 — SAL held-cart and quick-grid batch

Reviewed held-cart hold/restore/delete, current-cart clear and quick-grid edit/persistence paths. Added 11 direct-evidence applicability dispositions. Individually re-reviewed eight SAL unknown cells; all remain OPEN because a complete same-ID inverse or external delivery boundary is not established. T01a continues with later functional groups; no tests or application execution performed.

## 2026-01-08 — SAL sale posting and money paths

Source-reviewed sale creation, cancellation, specific-invoice settlement and cash refund. Added 15 code-backed applicability dispositions covering validation, arithmetic, cross-domain effects, persistence/replay and sync where explicit. SAL historical unknowns remain open. Structural validator only; no runtime checks.

## 2026-01-08 — SAL sale edit/return/cart batch

Reviewed posted sale edit, sale return create/edit/cancel, and draft add/quantity paths. Added 31 direct-source applicability decisions. Eight SAL unknown cells remain open. Current SAL group still has pending axes, so work continues.

## 2026-01-08 — SAL read/print/share follow-up

Resolved 57 additional SAL applicability cells from direct view, local-preference and PDF/OS source boundaries. Historical external-delivery unknowns remain OPEN. SAL's remaining pending cells concentrate in reversal and a small number of financial/output boundaries.

## SAL residual owner boundary

SAL has 10 applicability cells still PENDING, all reversal-axis questions for drafts/preferences or financial operations; eight historical unknown cells remain REVIEWED_OPEN. OD-008 records the source evidence and two possible owner boundaries. Work continues with independent T01a groups.

## 2026-01-08 — PUR creation/receipt/return/settlement batch

Started PUR and reviewed create/edit/delete draft, create/receive, purchase-return creation/edit and specific-invoice settlement. Added 37 direct-source applicability decisions. Both historical PUR unknown cells were individually reviewed and remain OPEN for output/reversal evidence boundaries.

## 2026-01-08 — PUR reversal, cash and UI batch

Reviewed purchase cancel/return, supplier cash refunds, return-refund collection, purchase history/print, draft lines, workstation clear, template duplication and received-purchase edit. Added 69 applicability dispositions. PUR unknowns remain OPEN (PUR-014.W external print; PUR-018.R reversal evidence boundary).

## PUR owner boundary and completion of source slices

Initial source review now covers PUR-001–020. Ten additional applicability cells were resolved where paired draft/edit operations or transient template boundaries were explicit. Two reversal applicability cells (PUR-003 and PUR-018) remain pending under OD-009; PUR-014.W and PUR-018.R remain OPEN. No PUR group closure asserted.

## 2026-01-08 — EXP financial workflow batch

Source-reviewed EXP-001–009 (drafts, posting, bulk, posted edit/cancel, credit settlement and cash refund), added 48 evidence-backed applicability dispositions, and individually re-reviewed all 13 EXP unknown cells as OPEN pending field-specific evidence thresholds. EXP catalog and output axes continue next.

## 2026-01-08 — EXP print and catalog batch

Reviewed EXP-010–018. Added 62 direct-source applicability decisions for statement/individual PDF output and category/type create/edit/archive preference state. EXP-009 refund was further classified across voucher/cash/restart boundaries. All 13 EXP unknowns remain individually REVIEWED_OPEN; reversal/output semantics remain an owner boundary.

## 2026-01-08 — INV warehouse and adjustment slice

Started INV, source-reviewed warehouse creation, sale warehouse/costing policy, stock adjustment/edit, waste/loss, expiry status/adjustment/reversal. Added 54 code-backed applicability dispositions. Individually re-reviewed 13 INV unknown cells; all remain OPEN where reversal/read-only or external output scope is unresolved.

## 2026-01-08 — INV counts and transfer creation batch

Reviewed INV-012–018 and INV-018 transfer creation, adding 42 direct applicability decisions. Count draft writes were distinguished from approval's stock/accounting variance transaction and explicit reversal. Remaining INV functions and all static output/report routes continue.

## 2026-01-08 — INV transfer lifecycle and read/output batch

Reviewed INV-019–034, including transfer edit, query/history, batch trace/integrity, printing/export, draft transfer lines and costing observer. Added 124 direct applicability dispositions, then 15 lifecycle/auto-correction follow-ups. Four read-only unknown R cells were resolved N/A from exact query/display source; nine INV unknowns remain OPEN. Six reversal applicability cells remain pending under OD-011.

## 2026-01-08 — MFG lifecycle and output source batch

Reviewed MFG-001–015 across BOM CRUD, cost estimate, order start/edit/delete, completion/edit/reversal, print and view routes, and recipe-dialog add/remove. Added 80 source-backed applicability dispositions and corrected the restart/physical persistence classifications for MFG-014/015 because those indexed UI actions only edit dialog-local state. MFG-011.R and MFG-012.R were individually resolved N/A from direct read/output route evidence; no printer delivery is asserted. MFG-002/003/006/007 R unknowns and six lifecycle reversal cells remain open under OD-012 because code does not define the accepted draft-operation reversal policy. Recount: REQUIRED 2,869, N/A 408, PENDING 1,319 of 4,596; 324 of 331 historical unknown cells remain OPEN. Static validator: `STRUCTURAL_OK: 383 functions, 67 risks, 0 without mapped cases; 324 unknown cells open; execution not assessed`. T01a remains open. No app/test files changed; no tests, analyzer, build, app, or Actions ran.

## 2026-01-08 — RPT reports and chart-of-accounts source batch

Reviewed RPT-001–023 across financial statements, ledger/journal, aging, cash, inventory/manufacturing reports, operational summary, dashboards, print output and chart-of-accounts UI/service. Added 158 applicability dispositions and corrected RPT-023's registry scope to include chart-account management, which the indexed page actually exposes. Four historical read/output R unknowns (RPT-017/018/019/020) were individually resolved N/A; RPT-023.R remains OPEN under OD-013 because its route mutates accounting master data and accepted reversal semantics are not defined. Recount: REQUIRED 2,901, N/A 534, PENDING 1,161; 320 of 331 residual unknown cells remain OPEN. Static validation follows in this batch; tests remain NOT_RUN.

## 2026-01-08 — SYS backup and recovery batch 1

Source-reviewed SYS-001–008 (encrypted backup export, selected-section import, merge service, recovery identity export, Direct recovery, host snapshot rebuild, business reset and local factory reset). Added 45 direct applicability dispositions. The eight historical SYS R unknowns remain OPEN under OD-014 because file artifacts, durable imports and destructive recovery/reset need an accepted reversal/recovery evidence definition. Remaining SYS-009–044 work continues; SYS group is not complete. Recount: REQUIRED 2,929, N/A 551, PENDING 1,116; OPEN unknowns 320. No export/import/reset/recovery operation was invoked.

## 2026-01-08 — SYS database tools batch

Reviewed SYS-009–012 and SYS-034–039: database browse/query, SQL export, row/cell and key editing/deletion, write-mode SQL and record add. Added 72 source-grounded applicability dispositions. Corrected unsupported “isolated admin only” descriptions: handlers check database-admin permission, but no isolated-profile guard appears in the cited source. Nine R unknowns remain open under OD-015; no database operation was run and no production database was accessed. Cumulative SYS review: 18/44 functions. Recount: REQUIRED 2,964, N/A 588, PENDING 1,044; OPEN unknowns 320.

## 2026-01-08 — SYS sync and device administration batch

Reviewed SYS-013–026, SYS-040 and SYS-043–044 (pairing, sync/test, automatic retry, host transfer, device control, sync configuration, trace clearing and LAN revocation-triggered reset). Added 111 source-grounded applicability dispositions and corrected SYS-017 to describe the automatic retry controller rather than imply a manual retry route. Fourteen historical unknowns remain OPEN under OD-016; remote host/device operations and the destructive background reset were not invoked. Cumulative SYS: 35/44 functions; 228 dispositions. Recount: REQUIRED 3,046, N/A 617, PENDING 933; OPEN unknowns 320.

## 2026-01-08 — SYS backup and Drive batch

Reviewed SYS-027–033 and SYS-041–042: local backup scheduling/create, Drive scheduling/connect/disconnect/upload/download, credential configuration import and folder-link copy. Added 59 source applicability dispositions. Nine historical R cells remain OPEN under OD-017 due distinct local settings, secret, file, remote Drive and clipboard boundaries. No file or external account action was performed. SYS source coverage is now 44/44 functions; some applicability and 40 unknown cells still prevent group/phase closure. Recount: REQUIRED 3,076, N/A 646, PENDING 874; OPEN unknowns 320.

## 2026-01-08 — AUX maintenance, assistant, startup and account batch 1

Reviewed AUX-001–018: health/integrity checks, updater, snapshot cleanup, assistant question/conversation/export, account view, subscriber parent, startup, automatic sync/backup, recovery checkpoint/verification, product-cost repair, readiness, diagnostic export and Cash Phase 7 migration. Added 136 applicability dispositions. Individually reviewed 25 residual cells: AUX-001.R, AUX-003.R and AUX-017.R resolved N/A from read/check/output-only source; 22 remain OPEN with per-cell findings. Product-cost repair and Cash Phase 7 expected results/recovery remain an owner decision under OD-018. Recount: REQUIRED 3,151, N/A 707, PENDING 738; OPEN unknowns 317. AUX continues (18/83 functions); no operation was run.

## 2026-01-08 — AUX assistant, subscriber, sync, update and diagnostics batch

Reviewed AUX-019–044: assistant provider/attachment, subscriber admin and read view, automatic sync/backup, supplier trace, updater check/download/cancel/install, Windows release download and diagnostic log/report actions. Added 172 applicability dispositions. Individually reviewed 44 residual cells: 12 read/check/download/copy R cells resolved N/A; other R/T/W/D/G/I cells remain OPEN with per-cell findings. Update check/download/cancel unknown trigger/write fields were restored to OPEN after recognizing their route-trigger/package-write boundaries; no generic business-state rationale closes them. External-state reversal questions are recorded under OD-019. Cumulative AUX: 44/83 functions and 72/145 unknown cells reviewed; 15 AUX unknowns resolved. Recount: REQUIRED 3,212, N/A 818, PENDING 566; OPEN unknowns 305.

## 2026-01-08 — AUX assistant history and shell lifecycle batch

Reviewed AUX-045–060: conversation start/reopen/rename/delete/retry, assistant report exports, provider model/key/consent settings, shell refresh, update check, periodic host status, graceful shutdown, queue recovery and accounting outbox recovery. Added 90 applicability dispositions. Individually reviewed all 41 unknown cells; six read/output-only R cells resolved N/A and 35 remain OPEN. Conversation/provider configuration, consent and background queue reversal criteria remain unverified. Cumulative AUX: 60/83 functions; 110/145 unknowns reviewed, 21 resolved. Recount: REQUIRED 3,247, N/A 873, PENDING 476; OPEN unknowns 299. No provider request, account mutation, app lifecycle or queue action was invoked.


## 2026-01-08 — AUX startup and migration batch

Reviewed AUX-061–083: startup identity/migration paths, sync history/outbox/ACK flows, posted snapshot backfill, pairing rollback, backup publication, cash ledger and inventory/account migration, Direct device registry maintenance, pairing/entitlement timers, dashboard cache, secure-storage migration, manufacturing input repair and report-summary rebuild. Added 99 applicability dispositions. Individually reviewed 35 historical cells; AUX-067.R was resolved N/A for transport listener restart, and 34 remain OPEN. Cumulative AUX: 83/83 functions and 145/145 unknowns reviewed; 22 resolved, 123 OPEN. Recount: REQUIRED 3,313, N/A 906, PENDING 377; OPEN unknowns 298. No startup, migration, sync, device, account, manufacturing or dashboard path was executed.

## 2026-01-08 — MFG/SYS residual applicability sweep

Rechecked remaining non-reversal applicability questions against direct code. MFG completion and reverse operations have explicit stock/journal reversal routes and were marked REQUIRED; MFG-004 cost estimation is cross-module; MFG-007 unposted order delete has no stock/accounting side effect; MFG-012 selected-order print has no independent calculation or cross-module query. Resolved eight SYS calculation cells as N/A for bounded recovery/SQL/row operations that parse/persist but do not compute business amounts. Recount: REQUIRED 3,316, N/A 917, PENDING 363; OPEN unknown cells remain 298. MFG reversal policy and SYS raw/recovery reversal questions remain open.

## 2026-01-08 — PRD/BAR residual applicability sweep

Resolved 22 additional direct-source cells: product-brand operation calculation scope, PRD-022 read-only supplier purchase insight boundaries, price-list print/CSV editor/unit-form boundaries, and barcode scan/generate/copy scopes. PRD-013–017 sync remains pending under OD-004 until the accepted sync evidence threshold is satisfied. Recount: REQUIRED 3,322, N/A 933, PENDING 341; OPEN unknowns 298.

## 2026-01-08 — CUS/SUP/CSH residual applicability sweep

Resolved 49 additional code-backed cells for customer/supplier ledger observers and cash routes. Customer/supplier balance/statement report observer retry, concurrency, failure, restart and sync axes are N/A where the bounded route only reads/outputs; CUS-008 empty/output boundary is REQUIRED. CSH-001–007 sync is REQUIRED because cash drawer/location/ledger state participates in unified snapshots; CSH-008 is REQUIRED because history load materializes legacy ledger rows. CSH-009–012 report boundaries and read/output scopes were dispositioned. Recount: REQUIRED 3,336, N/A 968, PENDING 292; OPEN unknown cells 298. No cash transaction, report, print or production action was run.

## 2026-01-08 — ACC edit boundary residual

Resolved ACC-002 invalid-boundary applicability from the account edit service: nonblank identity, system-account, hierarchy-cycle and duplicate-code guards precede persistent update. This is one additional disposition; no execution result is claimed. Recount: REQUIRED 3,337, N/A 968, PENDING 291; OPEN unknown cells remain 298. ACC sync and owner-policy reversal slots remain pending.

## 2026-01-08 — ACC persistence and snapshot sync residuals

Resolved retry, concurrency and failure-atomicity applicability for ACC-008–010 from their persistent multi-step service paths, and 13 ACC sync cells where written tables are explicitly included in the unified accounting snapshot/table mapping. Nine other ACC sync cells remain pending because the inspected sync mapping does not establish their contract; absence is not treated as N/A. Recount: REQUIRED 3,359, N/A 968, PENDING 269; OPEN unknown cells remain 298. Reversal applicability remains under OD-007.

## 2026-01-08 — Cross-group sync and cash expense residuals

Resolved SAL-011 sync applicability from cash-refund persistence and snapshot collections; resolved CSH-006 invalid-input, amount and cross-module applicability from the expense route and CashOperationService; and AUX-066 cross-service ACK/queue applicability from its protocol handler. CSH-006 dedicated UI exposure remains a separate owner scope question. Recount: REQUIRED 3,364, N/A 968, PENDING 264; OPEN unknown cells remain 298.

## 2026-01-08 — Product pricing snapshot sync

Resolved PRD-013–017 sync applicability from each price/history/override persistence path and the products/customers/suppliers unified snapshot collections consumed by snapshot sync. Delivery and conflict behavior remain unverified. Recount: REQUIRED 3,369, N/A 968, PENDING 259; OPEN unknown cells remain 298. PRD-009 remains blocked by the indexed operation scope mismatch (OD-003).

## 2026-01-08 — Individual unknown-cell metadata completion

Added individual REVIEWED_OPEN findings and code/comment citations to 58 previously unannotated OPEN ledger cells across INV, MFG, RPT, SEC, SET and SYS. No unknown was resolved by absence or counted as N/A. All 298 remaining OPEN unknown cells now have an individual review status, finding and evidence reference; 33 prior cells remain RESOLVED and one partial. Applicability remains REQUIRED 3,369 / N/A 968 / PENDING 259.

## 2026-01-08 — Approved classification evidence reconciliation 1

Added per-axis reason and direct source links to 19 previously approved SEC/BAR/CUS/SUP/CSH cells that lacked evidence fields. No dispositions were changed. Independent audit now finds 103 approved classifications still missing a stored reason or evidence list; those will be traced before closure. Pending applicability remains 259; all 298 OPEN unknown cells now have individual review fields.

## 2026-01-08 — Product/catalog evidence and scope reconciliation

Added per-cell source evidence to 18 PRD approvals. Reopened all seven approved applicability axes on PRD-009 because the indexed brand replace/delete function does not match the traced category/unit handler. Recount: REQUIRED 3,363, N/A 967, PENDING 266; 84 approved classifications still lack stored reason/evidence fields. All 298 open unknown cells remain individually reviewed.

## 2026-01-08 — Accounting evidence reconciliation

Added direct source reasons/evidence for 20 existing ACC decisions across account edit/activation, account roles, period close and single/batch depreciation. Recount remains REQUIRED 3,363 / N/A 967 / PENDING 266; 64 approved classifications still lack a stored reason or evidence list.

## 2026-01-08 — Expense evidence reconciliation

Added 15 direct-evidence rationales for EXP edit/cancel, credit settlement, cash refund, statement calculation and expense catalog boundaries. Recount remains REQUIRED 3,363 / N/A 967 / PENDING 266; 49 approved classifications still need stored reason/evidence fields.

## 2026-01-08 — Report evidence reconciliation

Added per-axis evidence for RPT trial-balance/income/cash-flow/tax/general-ledger reads and cross-domain lineage. Reclassified RPT-006 failure_atomicity to N/A from its read/display-only route. Recount: REQUIRED 3,362 / N/A 968 / PENDING 266; 39 approved classifications still lack stored reason/evidence fields.

## 2026-01-08 — Inventory, manufacturing and quotation evidence reconciliation

Added direct evidence for 16 existing decisions across inventory costing/count flows, BOM create/manufacturing completion and quotation draft line calculation. Recount remains REQUIRED 3,362 / N/A 968 / PENDING 266; 23 approved classifications remain without stored reason/evidence.

## 2026-01-08 — Sales and purchase evidence reconciliation

Added direct evidence for 23 existing SAL/PUR permission, return/refund, draft-line and cart-clear applicability classifications. Corrected PUR-014 permission rationale: the callback lacks a local gate, so REQUIRED denotes the access-control behavior needing review, not a gate that passed. Independent audit now finds zero approved classifications missing a reason or evidence reference. Recount: REQUIRED 3,362 / N/A 968 / PENDING 266.

## 2026-01-08 — Accounting cheque and sync-scope residual

Resolved ACC-011 cross-module applicability from its persisted customer/supplier party reference. Added OD-021 for nine accounting sync cells whose data tables are absent from the inspected snapshot mapping; the owner must choose shared sync scope or intentional device-local scope. Recount: REQUIRED 3,363 / N/A 968 / PENDING 265; 245 pending reversal cells and PRD-009 scope remain separate blockers.

## 2026-01-08 — Owner-decision coverage audit

Mapped all remaining pending applicability cells to explicit decision records; expanded OD-004, OD-007 and OD-012 to match current pending IDs and added OD-022 for customer/supplier/quotation/delivery reversibility. Counts remain REQUIRED 3,363 / N/A 968 / PENDING 265; 298 unknown cells are individually REVIEWED_OPEN, 0 approved classifications lack reasons/evidence. T01a remains blocked on 22 owner decision records; T01b has not started because its defined prerequisite is T01a closure.

## 2026-01-08 — Independent closure audit and owner-blocked checkpoint

Verified latest branch HEAD `969c9080d252172bc0dbacd44479ae4c641383b3`. Independent static audit: 4,596 applicability slots = 3,363 REQUIRED / 968 N/A / 265 PENDING; 0 approved classifications missing reason/evidence; 298 OPEN unknown cells, all with individual REVIEWED_OPEN finding and citations; 22 owner decision records remain open. All 383 functions have source review entries. Legacy review remains 600/600 PENDING and T01b is still gated because T01a is not closed. No test/Analyzer/build/app/Actions ran and no application/test source files changed during this continuation.


## 2026-01-08 — Owner policy application batch

- Applied the six owner-authorized policies and linked OD-001–OD-022 to those policies.
- Recomputed all 4,596 applicability slots directly from `obligations.json`: 3,428 REQUIRED, 1,168 N/A, 0 PENDING.
- Dispositioned all 298 previously OPEN unknown cells individually as scoped PARTIAL findings, preserving their source links; combined with 33 prior resolutions, OPEN is 0. No runtime result is claimed.
- PRD-009 remains the original F-ID, scoped to the source-backed category/unit service/API route; brand UI absence is a gap. CSH-006 remains the original F-ID and is service/API callable, with no separate direct-expense menu entry in the inspected UI.
- T01a independent semantic audit is still pending; T01b remains gated.


## T01a static closure audit — 2026-01-08

The independent static audit recomputed all 4,596 applicability cells from the canonical ledger: 3,428 REQUIRED, 1,168 N/A, 0 PENDING. It verified 331 resolved individual unknown cells, no missing reason/evidence, all function-to-case references present, and a successful structural validator run. T01a is `CLOSED_STATIC`; this is not a runtime correctness or test PASS claim.

## T01b legacy content batch — 2026-01-08

All 600 legacy declaration bodies were statically located and inventoried with exact source lines, assertion/verification snippets, classification, and content hashes in `LEGACY_CASE_REVIEW.json`. Initial types: 451 behavioral, 144 Source Contracts, 4 integration, 1 supporting. All remain `NOT_RUN`. Semantic review of 347 existing mappings and individual disposition of 253 unlinked cases remain open; risk/requirement mapping and review of the 374 authored scenarios remain in queue.


## T01b independent static closure audit — 2026-01-08

- Reviewed and classified 600/600 legacy declarations. 576 map to function scopes; 24 are documented supporting-only.
- Recorded assertion evidence, declaration lines, complete-body hashes, matrix references, test type, and mapping rationale in `LEGACY_CASE_REVIEW.json`.
- Rechecked function/risk references; structural validation reports zero dangling references.
- Preserved and inventoried all 374 authored T01c scenarios. All 67 risks have at least one authored scenario link.
- Identified two byte-identical duplicate declaration pairs (LEG-436/438 and LEG-437/439).
- Initial count was 2,160 REQUIRED function-axis coverage gaps in `T01C_GAPS.csv`; this was superseded by the coverage classification correction below, which established the current count of 2,456. At that initial point, 1,268 required slots had planned test cases, all NOT_RUN.
- T01c is marked READY_FOR_EXECUTION; no test, build, analyzer, app, or Actions workflow was run.


## Coverage classification correction

A follow-up audit found 148 authored scenarios whose own scopes explicitly describe source-contract-only checks. These were being counted as behavioral planned coverage. They are now separately classified and excluded from behavioral coverage unless another behavioral case independently supports the same function-axis.

- 392 coverage rows had one or more source-contract IDs reclassified.
- 296 REQUIRED rows lost their only behavioral/authored link and moved to T01c gaps.
- 96 other affected rows retain an independent planned behavioral case.
- Corrected planned rows: 972 of 3,428 REQUIRED.
- Corrected T01c gap rows: 2,456, made up of 2,065 without any case link, 370 with source-contract-only cases, and 21 with supporting-only cases.
- A static-validator guard now rejects source-contract-only IDs in behavioral coverage and verifies the gap row set.
- All test declarations remain NOT_RUN. No application code or tests were changed, and no tests, analyzer, build, app, or Actions were run.


## Partial unknown disposition wording correction

The 298 scoped partial unknown-cell dispositions were retained as resolved under the owner-approved evidence policy. Their explanatory text was normalized so it no longer says to leave the same cell open. Remaining unverified behavior stays listed as a T01c obligation. A validator guard now checks the disposition count, owner policy marker, and absence of contradictory wording. No runtime behavior is claimed.


## Function-level applicability summary correction

All 383 functions have the normal applicability axis marked REQUIRED in the canonical obligations ledger. The registry's function-level summary still showed the stale initial value PENDING, despite all 4,596 axis slots being adjudicated. It now records function applicability as REQUIRED and review status as ADJUDICATED. The static validator now checks this summary against the closed T01a state. No execution result is implied.


## Task queue reconciliation

Updated TASK_QUEUE.json to remove stale owner-blocked and pre-correction counts. It now reflects T01a/T01b static closure, 600 reviewed legacy declarations, 331 individually dispositioned unknown cells, and 2,456 T01c coverage gaps. T01c execution remains outside this repair task.

## 2026-12-22 — T01c implementation started: manufacturing recipe cost estimate

- Added `AUD-MFG-ESTIMATE-COST` in `test/runtime_audit_manufacturing_cost_estimate_test.dart`. The isolated SQLite AppStore scenario asserts component name resolution, quantity preservation, fallback cost, exact line cost and output-normalized unit cost, and confirms the input draft remains unchanged.
- Linked the behavioral scenario to MFG-004 calculation in the coverage matrix. Planned behavioral rows increased from 972 to 973; actionable REQUIRED gaps decreased from 2,456 to 2,455.
- All scenarios remain `NOT_RUN`. No Flutter/Dart tests, analyzer, build, app, or Actions were run. The static validator passed after updating its scenario census to derive from the registry and enforce registry/review ID parity.
- Next independent batch: INV inventory count, transfer, waste/loss, and batch trace workflows.

## 2026-12-22 — Inventory count approval calculation coverage

- Improved the existing `AUD-INV-COUNT-REPORT` behavioral case with direct post-approval SQLite inventory assertions: shortage 10→8, surplus 5→6, and zero variance remains 5.
- Linked its existing exact signed variance and carrying-value assertions to INV-015 calculation. Planned behavioral rows are now 974; actionable REQUIRED gaps are 2,454.
- No new scenario was created in this batch. Test status remains `NOT_RUN`; no test runner, analyzer, build, app, or Actions were run.
- Next batch: INV transfer and waste/loss workflows.

## 2026-12-22 — Inventory waste posting behavior

- Added `AUD-INV-WASTE-POST`, a disposable SQLite AppStore scenario for a ten-unit, $5-cost product with three expired units recorded as waste.
- Independent assertions cover seven remaining units, the persisted negative waste movement and classification, and balanced $15 inventory-expiry/merchandise journal lines. It is linked to INV-006 normal, calculation, physical read/write, and cross-module axes.
- Planned behavioral rows are now 978; actionable REQUIRED gaps are 2,450. The scenario remains `NOT_RUN`; static validation only.
- Next batch: warehouse transfer and remaining inventory lifecycle gaps.

## 2026-12-22 — Warehouse transfer quantity calculation

- Strengthened the existing multi-product AppStore/SQLite transfer case with independent per-product quantity assertions (3 and 7), in addition to the expected aggregate of 10 and source/destination stock results.
- Linked that behavioral case to INV-018 calculation. Planned behavioral rows are now 979; actionable REQUIRED gaps are 2,449.
- No test runner or analyzer was run. All tests remain `NOT_RUN`.

## 2026-12-22 — Inventory waste rejection boundaries

- Added a second isolated case in `AUD-INV-WASTE-POST` that denies an unauthorized user and rejects zero quantity; it asserts stock stays at ten and no waste movement or journal is persisted.
- Mapped the independent rejection assertions to INV-006 invalid-boundary, permissions, and failure-atomicity axes. Planned behavioral rows are now 982; actionable REQUIRED gaps are 2,446.
- Both waste cases remain `NOT_RUN`; this batch used only static validation.

## 2026-12-22 — Inventory waste reversal and replay protection

- Added `AUD-INV-WASTE-REV` to reverse a two-unit, $12 waste event. It asserts restored stock, a linked +2 reversal movement, exact inverse debit/credit lines, and rejection of a second reversal with no additional mutation.
- Linked behavioral assertions to INV-007 normal, calculation, physical read/write, cross-module, retry/idempotency, and reversal axes. Planned behavioral rows are now 994; actionable REQUIRED gaps are 2,440.
- New reversal case remains `NOT_RUN`; structural validation only.

## 2026-12-22 — Posted inventory adjustment edit

- Added `AUD-INV-ADJUST-EDIT`: a posted +5 stock adjustment is edited to +2, with zero-delta and stale-version requests rejected.
- Assertions check unchanged state after both rejected edits, exact final SQLite quantity/version, and the original movement plus linked reversal and replacement movement.
- Linked it to INV-005 invalid-boundary, calculation, failure-atomicity, and reversal axes. Planned behavioral rows are now 998; actionable REQUIRED gaps are 2,436. Execution remains `NOT_RUN`.

## 2026-12-22 — Cash-flow and drawer report behavior links

- Reused `AUD-CASHFLOW-RECONCILIATION` for RPT-004 calculation and invalid-boundary rows. The existing case independently asserts cash-flow classifications and totals and includes journal entries before, inside, and after the selected period.
- Reused `AUD-RPT-DRAWER-VARIANCE` for RPT-011 physical reads/writes; it opens/closes the isolated SQLite drawer and checks the persisted shortage and counted values.
- No tests or scenarios were added. Planned behavioral rows are now 1,001; actionable REQUIRED gaps are 2,433. All cases remain `NOT_RUN`.

## 2026-12-22 — Cash/bank movement report calculation link

- Reused `AUD-RPT-CASH-BANK` for RPT-010 calculation. Its SQLite journal fixture independently expects $30 inflow, $8 outflow, and $22 closing cash.
- Planned behavioral rows are now 1,002; actionable REQUIRED gaps are 2,432. No test was added or run.

## 2026-12-22 — Static closure guard expansion

- Extended `tool/validate_t01_closure.py` to reject duplicate IDs/rows, dangling matrix case references, and planned behavioral coverage without a behavioral case; it already rejects source-contract-only behavioral claims.
- Static result: `duplicate_ids=0`, `unsupported_coverage=0`, `dangling_references=0`, with 2,432 actionable gaps remaining. No test execution was performed.

## 2026-12-22 — Security account and role persistence assertions

- Improved the existing user-edit and role-edit SQLite scenarios to re-read each edited record through `BusinessSqliteStore` and assert persisted normalized identity, active state, and permission values.
- Linked these independent persistence assertions to SEC-005 and SEC-008 physical-read/write rows. Planned behavioral rows are now 1,004; actionable REQUIRED gaps are 2,430.
- No new tests or scenarios were added. Existing cases remain `NOT_RUN`.

## 2026-12-22 — Backup import parse-failure atomicity

- Added `AUD-BACKUP-IMPORT-ATOMIC`, which seeds SQLite product/customer records, submits malformed backup JSON, requires the parse failure, and independently rereads both records to verify neither changed.
- Linked to SYS-002 invalid-boundary and failure-atomicity axes. Planned behavioral rows are now 1,006; actionable REQUIRED gaps are 2,428. The new case is `NOT_RUN`.

## 2026-12-22 — Backup import parse-failure atomicity

- Added `AUD-BACKUP-IMPORT-ATOMIC`, which seeds SQLite product/customer records, submits malformed backup JSON, requires the parse failure, and independently rereads both records to verify neither changed.
- Linked it to SYS-002 invalid-boundary and failure-atomicity rows; the invalid-boundary row already had a behavioral case and now has an additional specific assertion. Planned rows are now 1,005; actionable REQUIRED gaps are 2,429. The new case remains `NOT_RUN`.

## 2026-12-22 — Matrix and checkpoint recount correction

- Recomputed counts directly from all 4,596 matrix rows. The correct current totals are 999 REQUIRED rows planned and 2,429 gaps (29.14% planned coverage). A previous checkpoint summary was six planned rows too high; corrected checkpoint and queue summaries to the matrix count.
- Rewrote `COVERAGE_MATRIX.md` with current coverage percentages for all 12 approved axes and 18 function groups.
- Extended the static validator to recompute planned rows and require `planned + gaps = 3,428`.

## Resume point

T01c remains open with 2,429 gaps. Continue the INV workflow queue item in this order: INV-005 remaining permission/retry/concurrency/restart/sync, INV-006/007 remaining concurrency/restart/sync and permission boundaries, INV-015 restart, then INV-018 permission/cross-module/concurrency/reversal/restart/sync. Keep execution status `NOT_RUN`; do not advance to T02.
