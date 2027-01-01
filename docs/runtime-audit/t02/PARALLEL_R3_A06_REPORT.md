# T02 Round 3 — A06 focused independent review

## Authority and scope

- Repository: `abedkilany/POS-System`; branch: `audit/t02/parallel-r1-a06`.
- Starting head: `7ea8c4bcc30a8c6f1200de3ad4748ca85d639c3b`, the exact A06 R2 head required by the R3 protocol. The immutable production/test tree is `3c35b69e9b701540b6454530f9715f19e36290f5`.
- Read `PARALLEL_R1_PROTOCOL.md` from the A06 branch, and read the R3 protocol, full assignment file, and R2 central quality gate from central commit `6f3c8c051bda6009064dfb4dcb96a6621bf695bd`; central material was fetched/read without merging or editing that branch. Reopened A06 R2 evidence at `7ea8c4bcc30a8c6f1200de3ad4748ca85d639c3b` and A03 R2 evidence at `d77d0bfa384ed2c36d7231f9ce6846a6b096b2cb`, the exact owner commits in the assignment.
- Scope is exactly 26 cases: 13 A06 R2 inconclusives (`AUX-075` ten axes, `SET-012.invalid_boundary`, `SET-016.invalid_boundary`, `SET-016.restart`) and 13 A03 R2 valid candidates (`SUP-005` six axes and `SAL-015` seven axes). No other requirement was reopened.
- Work was performed solo. No worker or subagent was used. Luna 6 High was not exposed as an available model selector in this session; no model switching was possible.
- Review mode is static. All execution values are `NOT_RUN`.

## Results and old/new reconciliation

| R2 owner and disposition | R3 valid | R3 defect | R3 inconclusive | Total |
|---|---:|---:|---:|---:|
| A06 — `REVIEWED_INCONCLUSIVE_NOT_RUN` | 2 | 4 | 7 | 13 |
| A03 — `REVIEWED_VALID_NOT_RUN` | 13 | 0 | 0 | 13 |
| **Total** | **15** | **4** | **7** | **26** |

Assigned: **26**; substantively re-reviewed: **26**; `PENDING_R3`: **0**.

Two A06 cases resolved as valid are `SET-012.invalid_boundary` and `SET-016.invalid_boundary`. Four `AUX-075` cases are defects under one shared root (`normal`, `cross_module`, `physical_reads_writes`, `restart`). Six `AUX-075` axes remain inconclusive (`concurrency`, `failure_atomicity`, `invalid_boundary`, `permissions`, `retry_idempotency`, `sync`); current witnesses do not cover successful overlapping adoption, failure during registry save, invalid Direct payload filtering, the adoption permission boundary, idempotent repeated adoption, or sync-event/ACK behavior on the current route. `SET-016.restart` also remains inconclusive because the available witness does not close and reopen SQLite or reconstruct a fresh store.

All 13 reassigned A03 candidates remain valid after replacing nonexistent source locators with current paths and matching the cited test calls/assertions: `SUP-005` six axes and `SAL-015` seven axes. The supplier invalid-boundary claim is scoped to the empty-ledger/no-activity state; the sale invalid-boundary claim is scoped to a stale quick-grid reference to an inactive product. The print invalid-boundary claim is scoped to unsupported persisted paper-format fallback. No classification is a runtime pass.

## API and locator cross-check

All CSV source and witness references were checked against the immutable reviewed tree for file existence and line bounds. Supplier witness calls match current `createPurchase` and `settleAccountPayment` signatures, including the named `idempotencyKey`; the sale fixtures match current Catalog price-list setters and SalesPage cart insertion APIs. The monitoring path matches current `listDevicesWithLimit` result handling and the local adoption call. Settings witnesses match current `PrintSettings.fromJson` and cash-drawer link APIs. The two nonexistent A03 locators were replaced with the current implementation paths; neither nonexistent path is used as a source or witness locator in this batch. This was static source/test inspection only; selectors were not executed.

## Technical findings

### Direct device monitoring (`AUX-075`)

The current settings route embeds `SyncMonitoringSection`. It calls `listDevicesWithLimit`, and on a successful response it may adopt eligible linked Client rows into the local Host registry. The current code rechecks Host identity and `syncManage` at the serialized write boundary. The focused current-tree test serves `/api/sync/devices`, inserts a new Direct-only client, checks the adopted registry row and stored setting, closes the fixture, reopens the same SQLite file, and reads the adopted name back. The R2 local-normal selector also covers the no-control-plane fallback, which remains read-only; it does not cover migration of an existing `pairedDevices` entry in the configured-control-plane path.

**R3-A06-D001 — same-length Host registry migration is not saved (production).** `LanSyncSettings.load()` parses through `fromJson`, which already migrates `pairedDevices` into `hostRegistry` in memory without the current Host ID. The monitoring caller then invokes `withMigratedHostRegistry(currentHostId)`; that can update existing entry fields (device token, host ID, active status) while preserving map length. The caller sets `changed` only from the length delta. A valid successful `/api/sync/devices` response may contain an empty `devices` list and is still marked `readSucceeded=true`; adoption then has no row loop to set `changed=true`, so the final `settings.save` is skipped. This makes the migration-loss scenario independent of device metadata. After reopen, the older persisted registry values remain. The positive new-client witness does not exercise this existing paired-device migration branch. This one root affects `AUX-075.normal`, `.cross_module`, `.physical_reads_writes`, and `.restart`; these are four affected axes, not four root defects.

The separate `repairLegacyDirectDeviceLinks` API is an explicit rejection stub. Its overlapping legacy API witness proves those retired service calls reject without remote requests or local/sync-table mutation; it does not substitute for concurrency or retry evidence on the current monitoring adoption route. A failed list request proves LAN settings remain byte-identical when failure occurs before adoption, but no witness injects failure into the target registry save. The restricted-actor witness covers deletion of a LAN registry row, not automatic adoption under missing `syncManage`. The revoked-row witness covers a preexisting LAN registry row, not filtering invalid Direct payload rows. These are the exact remaining limits.

### Supplier subledger (`SUP-005`)

A03 cited nonexistent `accounting_page_suppliers.dart`. The current UI implementation is in `accounting_page_subledgers.dart`, behind the existing `AccountingPage.canViewAccounting` page gate. Existing test calls match current `createPurchase`, `settleAccountPayment`, and `Product` APIs. The test performs independent SQL reads of purchase, purchase-item, and posted payment-voucher records, then checks the rendered supplier ledger, reference, payment amount, and remaining balance. The separate empty-ledger witness asserts no transactions, zero supplier balance, and zero purchase/payment rows. These static assertions support only their specified fixtures and do not establish negative payment validation or all payment-allocation rules.

### Sale cart (`SAL-015`)

A03 cited nonexistent `sale_price_list.dart`. The current price-list lookup is in the Catalog domain and the selected price is applied in `sales_page_customer_shift.dart` before `_addProduct` inserts it into `SaleCart`. The current `canSell` gate returns before cart mutation. Existing tests match those APIs: wholesale price 9, two units, and persisted sale total 18; a sales-view-only actor cannot add; a stale inactive quick-grid product is omitted; an unposted cart draft is read from SQLite and restored after a fresh store/SQLite reopen while the pre-post business snapshot remains unchanged. The draft is a local persisted draft, not a posted sale or stock mutation.

### Settings boundaries

`SET-012.invalid_boundary` was previously tied to document numbering. The current print settings model normalizes unsupported formats to the document default, and `test/print_settings_test.dart` checks that fallback. This resolves the setting-specific boundary to that narrow persisted-format case. `SET-016.invalid_boundary` was previously summarized from only the successful drawer link. The complete referenced W15 test also supplies empty cash-location and device IDs, expects `ArgumentError`, and verifies the earlier link remains. Current service guards precede the transaction. `SET-016.restart` remains inconclusive: same-process database reload/readback is not a close/reopen restart witness.

## Defect roots and execution

- New R3 defect roots: **1** (`R3-A06-D001`); defect-affected cases: **4** (`AUX-075.normal`, `.cross_module`, `.physical_reads_writes`, `.restart`). The root is a production persistence-change detection defect described above.
- Unique assigned IDs: 26; unique evidence rows: 26; missing assigned IDs: 0; duplicate IDs: 0; foreign IDs: 0.
- Execution: 26 `NOT_RUN`; no Tests, Analyzer, Build, app, Actions, or runtime database operation was launched.
- No application, test, central register, Main, R1, or R2 file was changed. Only the R3 A06 evidence CSV and report are submission artifacts.

## Closeout

- Solo review duration: **60 minutes 2 seconds** (2027-01-01 20:38:27–21:38:29 UTC); target 60 minutes, maximum 90 minutes.
- R1 and R2 evidence remains unchanged. The central register, central assignments, central gate, and Main remain unchanged.
- Central acceptance and any repair assignment remain with the central reviewer.
