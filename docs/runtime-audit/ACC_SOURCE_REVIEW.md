# ACC source review notes (T01a)

Baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. Reviews below classify applicability from the service/UI implementation. They do not record test execution or assert successful behavior.

## ACC-001–005: account master and roles

- **ACC-001 create account:** service validates code/name/type/normal balance, duplicate code and parent, inserts into SQLite, invalidates/account-notifies and writes audit. Invalid-boundary, cross-module, retry, concurrency and failure applicability are REQUIRED; calculation is N/A.
- **ACC-002 edit account:** validates account ID/payload, hierarchy cycle/system-account constraints and duplicate code, then updates persistent account and audit state. Calculation is N/A; other pending mutation axes are REQUIRED.
- **ACC-003 activate/deactivate:** updates shared accounting account status guarded by account/system constraints; calculation N/A; invalid-boundary, cross-module, retry, concurrency and failure applicability REQUIRED. Existing partial reversal evidence remains unchanged.
- **ACC-004 delete account:** deletion route checks account identity and use constraints before changing persistent account state; calculation N/A, with invalid-boundary/cross-module/retry/concurrency/failure REQUIRED.
- **ACC-005 configure account roles:** role assignments are shared accounting configuration consumed by posting paths; invalid-boundary/retry/concurrency/failure applicability REQUIRED, calculation N/A. Sync remains pending until its outbound accounting synchronization boundary is traced.

## ACC-006–013: journals, cash setup and cheques

- **ACC-006 post manual journal:** `accounting_service_manual_journals.dart#L3-L26` routes a manual draft to `createPostedEntry`; posting consumes debit/credit lines. Invalid-boundary, calculation and cross-module are REQUIRED. This is a journal/ledger write, not an execution result.
- **ACC-007 edit manual journal:** `accounting_service_manual_journals.dart#L28-L120` validates a balanced draft, manual source, posted active state and optimistic active-family version. It reverses the active manual member then posts an append-only member. Invalid-boundary, calculation, cross-module and reversal applicability are REQUIRED; behavioral outcomes remain untested.
- **ACC-008 create cash location:** `accounting_service_cash_transfers.dart#L3-L66` rejects an empty name, resolves/validates an account, may create an accounting account, and inserts the location with zero current balance. Invalid-boundary and cross-module are REQUIRED; calculation is N/A for this metadata operation.
- **ACC-009 record opening balance:** `accounting_service_cash_drawers.dart#L6-L57` rejects nonpositive values and duplicate opening references, rounds the amount, and within a transaction posts equal debit/credit lines and updates the location balance. Invalid-boundary, calculation and cross-module are REQUIRED.
- **ACC-010 create payment account:** `accounting_service_cash_transfers.dart#L397-L446` validates the linked account snapshot then inserts payment-account metadata/default selection. Invalid-boundary and cross-module are REQUIRED; calculation is N/A.
- **ACC-011 create cheque:** `accounting_service_cash_transfers.dart#L448-L495` rejects nonpositive cleaned amount, normalizes direction and rounds persisted amount. Invalid-boundary and calculation are REQUIRED. This method writes cheque state; no ledger impact is inferred.
- **ACC-012 settle cheque / ACC-013 bounce cheque:** `accounting_service_cash_transfers.dart#L497-L570` selects only pending cheques, otherwise returns, and updates cheque status (bounce also appends a reason) plus audit. Eligibility/repeat boundaries are REQUIRED. Calculation and cross-module are N/A for these bounded methods because they contain no amount-derived value or ledger/cash write.

## Unknown cells and remaining work

The 12 ACC unknown cells were individually reviewed against Issue #15 comment `7847797774` and remain `REVIEWED_OPEN` under owner decision OD-007. Bounded accounting service/UI search found no same-ID inverse for account create/edit/delete, role configuration, cash location/opening/payment-account create, period close/create or master-data create. No neighboring operation was treated as exact rollback. ACC-014–022 still require source review, including VAT settings, asset creation/depreciation, period creation/close and master-data routes. Sync/restart/retry/concurrency/failure axes remain pending wherever the source boundary does not resolve their applicability.

## ACC-014–022: periods, tax, assets and master data

- **ACC-014 close period:** `accounting_service_cash_drawers.dart#L435-L474` no-ops for a missing/already-closed period, computes trial-balance totals, rejects imbalance and persists closed status. Invalid-boundary is REQUIRED; calculation/cross-module and persistent-write axes were already REQUIRED. Reversal/sync remain unresolved.
- **ACC-015/021/022 create master data / cost center / branch:** `accounting_service_accounting_helpers.dart#L3-L31` allows only `cost_centers` or `accounting_branches`, inserts code/name and audit state; the advanced UI binds each indexed operation to the corresponding table (`accounting_page_advanced.dart#L224-L257`). Invalid-boundary and cross-module are REQUIRED; calculation is N/A. Durable-write retry/concurrency/failure applicability is REQUIRED; outcomes are unverified.
- **ACC-016 default VAT/tax profile:** settings UI routes edits to `updateDefaultTaxRatePercent` / `updateTaxConfiguration`; `app_store_persistence_sync_core_maintenance.dart#L360-L510` normalizes and persists tax configuration. Tax calculations consume rate/profile configuration (`accounting_service_accounting_helpers.dart#L70-L106`). Invalid-boundary, calculation, cross-module and persistent-write axes are REQUIRED. No expected tax result or persistence success is claimed.
- **ACC-017 create fixed asset:** `accounting_service_fixed_assets.dart#L3-L130` validates positive purchase amount and eligible accounts, requires an open drawer for cash payment, inserts a fixed asset and posts the acquisition journal. Invalid-boundary, calculation and cross-module are REQUIRED.
- **ACC-018/019 depreciation per asset/all:** `accounting_service_fixed_assets.dart#L260-L455` selects eligible assets, computes capped elapsed months and rounded monthly/remaining amounts, checks existing period rows, and transactionally posts depreciation journal and record. Invalid-boundary is REQUIRED; calculation/cross-module and persistent-write axes are REQUIRED. Idempotency and arithmetic outcomes are not verified.
- **ACC-020 create period:** `accounting_service_cash_drawers.dart#L398-L433` persists the supplied start/end UTC values and name; it does not enforce date ordering. Invalid-input boundary remains applicable to review; calculation is N/A; the record is consumed by close-period flow. Retry/concurrency/failure applicability is REQUIRED because this is a persistent insert.

The 12 ACC unknown cells remain `REVIEWED_OPEN` under OD-007. No synchronization result was inferred from local persistence. ACC reversal and sync evidence remains a blocker to phase closure.

## ACC residual retry and snapshot synchronization pass

ACC-008/009/010 retry, concurrency and failure-atomicity slots are REQUIRED from their actual multi-step writes (cash location plus optional linked account/default selection; opening journal plus balance update in a transaction; payment-account/default update). ACC-001–010, ACC-014, ACC-016 and ACC-020 sync slots are REQUIRED because their affected accounting tables appear in the unified snapshot section and explicit snapshot-to-SQLite table map. ACC-011–013, ACC-015, ACC-017–019 and ACC-021/022 remain sync PENDING: the inspected accounting snapshot mapping does not include their cheque, fixed-asset, cost-center or branch tables, and absence of a mapping alone is not used to assert N/A or to invent a sync contract. Reversal slots remain under OD-007.

## Evidence-field reconciliation

Added direct service reasons/evidence for ACC-002/003 account writes, ACC-005 persisted role settings and posting consumers, ACC-014 trial-balance/period-close boundaries, and ACC-018/019 depreciation arithmetic, fixed-asset persistence, journal integration and duplicate/concurrency checks. These are applicability classifications; no runtime success is asserted.

## Cheque cross-module and sync scope

ACC-011 cross_module is REQUIRED because cheque creation persists party type/ID together with cheque state. ACC-011–013 cheque sync, ACC-015/021/022 cost-center/branch master-data sync, and ACC-017–019 fixed-asset/depreciation sync remain PENDING: direct source search found these tables absent from the cash/accounting unified snapshot/table map and no alternate registered sync mapping in the inspected sync/snapshot owners. Their local writes are evidenced, but the source alone cannot decide whether these datasets are intentionally local-only or omitted from device synchronization.
