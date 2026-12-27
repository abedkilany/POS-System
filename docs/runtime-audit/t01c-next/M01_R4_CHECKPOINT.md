# M01 R4 execution checkpoint

Protocol: `R10_EXECUTION_PROTOCOL.md` at `ca70c8a96c23209604fcbdfbe91495d8e868286a`.
Assignment snapshot: `R10_EXECUTION_ASSIGNMENTS.csv` source snapshot `f70b49f1e52d7165e42d352fc64e47aff15f1285`.
Branch: `audit/t01c/next/arch-m01-r4`, created from central R10 head `ca70c8a96c23209604fcbdfbe91495d8e868286a`.

All entries below remain `NOT_RUN`. This sub-batch does not promote ledger status. Existing runtime evidence is cited as a pinned candidate only. No application code or central ledger was changed.

## Sub-batch 1: assignment rows 1–8

| Seq | Requirement | Reviewed candidate / result | Revision and SHA-256 | Next |
| ---: | --- | --- | --- | --- |
| 1 | `PUR-001.retry_idempotency` | `test/runtime_audit_w02_purchase_gap_cases_test.dart`, `workstation suppresses a second in-flight draft submission` (line 193). It proves the workstation route suppresses the second callback and leaves one draft. The indexed dialog create route is separate and has no equivalent in-flight guard; keep PARTIAL and refer the unguarded route as a specific gap. | R10 base `ca70c8a96c23209604fcbdfbe91495d8e868286a`; `e97e94f7a832d0157e2a73d974164e18c0f0b88a19cccb0ac4243e1321a7f9d5` | 2 |
| 2 | `ACC-008.retry_idempotency` | `test/runtime_audit_w04_cash_cheque_behavior_test.dart`, `concurrent cash location retries with one code leave one location` (line 780). Two same-code submissions are observed; SQL finds one active location. Linked-account/default failure behavior is outside this witness. | R4 source commit; test file SHA-256 below | 3 |
| 3 | `ACC-010.retry_idempotency` | `test/runtime_audit_w04_cash_cheque_behavior_test.dart`, `concurrent payment account creation retries keep one account record` (line 1464). SQL observes one named account and one active default. | R4 source commit; test file SHA-256 below | 4 |
| 4 | `ACC-012.failure_atomicity` | Added `cheque settlement and bounce roll back status when audit write fails` (line 1102) in `test/runtime_audit_w04_cash_cheque_behavior_test.dart`. Injects `accounting_audit_log` failure after the status update and asserts pending status/no event. Source at `accounting_service_cash_transfers.dart` updates the cheque before the separately awaited audit write; central repair referral required. | `035a73a335acf6e870b8ac03ae5e7ed43e494012`; test file SHA-256 below | 5 |
| 5 | `ACC-013.failure_atomicity` | Same focused test at line 1102 covers bounce and asserts no note/status mutation when its audit append fails. The same separate-write source boundary applies; central repair referral required. | `035a73a335acf6e870b8ac03ae5e7ed43e494012`; test file SHA-256 below | 6 |
| 6 | `ACC-014.reversal` | `test/runtime_audit_w03_accounting_behavior_test.dart`, `closed period blocks reversal without changing the original journal` (line 1000). It checks rejection and unchanged original state; it does not prove a successful compensating journal or equal-and-opposite balance. Keep PARTIAL. | R10 base `ca70c8a96c23209604fcbdfbe91495d8e868286a`; `7ddf77d2cc5e5a41115ac4f2b44f765cfb6b8f271fba6a337b9b60b5fece9c5c` | 7 |
| 7 | `ACC-016.retry_idempotency` | `test/runtime_audit_w03_accounting_behavior_test.dart`, `default VAT setting enforces permissions, clamps boundaries and persists repeat updates` (line 1159). It repeats an identical update, reads the setting row, checks one row, and overlaps two supported values. No separate tax-profile CRUD is claimed. Keep PARTIAL. | R10 base `ca70c8a96c23209604fcbdfbe91495d8e868286a`; `7ddf77d2cc5e5a41115ac4f2b44f765cfb6b8f271fba6a337b9b60b5fece9c5c` | 8 |
| 8 | `AUX-074.reversal` | `test/runtime_audit_w03_accounting_behavior_test.dart`, `foundation initialization recovers after an aborted default account seed` (line 1307). It asserts rollback of initial seed rows and successful retry; this is recovery evidence, not a compensating reversal. Preserve PARTIAL and request central classification review for the axis mapping. | R10 base `ca70c8a96c23209604fcbdfbe91495d8e868286a`; `7ddf77d2cc5e5a41115ac4f2b44f765cfb6b8f271fba6a337b9b60b5fece9c5c` | 9 |

`test/runtime_audit_w04_cash_cheque_behavior_test.dart` SHA-256 for this sub-batch: `cae11b1617d7ab4a8f1da4fc63899d72f87d43f8f595f844f57f9fadddda9773`.

## Batch position

Sub-batch 1 (assignment rows 1–8) is committed. Sub-batch 2 (rows 9–17) has been pushed in commits `11f61be` and `b98c316`.

## Sub-batch 2: assignment rows 9–17

| Seq | Requirement | Reviewed candidate / result | Revision and SHA-256 | Next |
| ---: | --- | --- | --- | --- |
| 9 | `EXP-001.failure_atomicity` | `test/runtime_audit_m01_r4_expense_batch1_test.dart`, `[AUD-T01C-W05-023] failed draft persistence leaves no SQLite or in-memory row` (line 113). Triggered SQLite insert rejection is checked against durable row, AppStore row, and appended sync change. Source mutates in-memory expense and outbox before `_saveDirty`; central repair referral required. | `11f61be`; `e870d974eafbe36b1f6d963dc620e4f93a9990212f34617891a45abd4c80c35b` | 10 |
| 10 | `EXP-009.reversal` | `test/runtime_audit_m01_r4_expense_batch1_test.dart`, `[AUD-T01C-W05-033] reversing a refund restores cash and preserves linked ledger and journal history` (line 149). Checks $20 cash compensation, original/inverse ledger linkage, original/reversing journal linkage and balanced $40 total debit/credit. | `11f61be`; `44f346ee8f59031380e5d30bb07f9179eb0aa1d9af388d4c002642ba6af7a137` | 11 |
| 11 | `PUR-014.retry_idempotency` | `test/runtime_audit_w02_purchase_gap_cases_test.dart`, `purchase print retries dispatch the invoice PDF and preserve purchase rows` (line 1194). The print platform observer receives two PDFs for two same-intent calls; both are valid PDF payloads and purchase/item rows remain unchanged. External printer delivery is outside OD-010's app boundary. | `b98c316`; `c405c367dacf9029ef7a6f21bfb2136b049970eab1a8d9045bba3b0e1b6af937` | 12 |
| 12 | `SAL-004.restart` | `test/runtime_audit_m01_r4_sales_batch1_test.dart`, `AUD-T01C-W01-0044 cleared draft remains empty after SQLite restart` (line 128). Selectively imported from the pinned W01 witness; clears draft, reopens SQLite and checks cart/sale/stock postimage. | Witness revision `9f65f04fa7fedc9dc74be5c22ad8310a8d0fd8b9`; blob `b6790707df7d59ee6c6c6e9f40afad54a814de19`; R4 commit `11f61be`; local test SHA-256 `e870d974eafbe36b1f6d963dc620e4f93a9990212f34617891a45abd4c80c35b` | 13 |
| 13 | `SAL-014.permissions` | Same file, `AUD-T01C-W01-0059 view-only role cannot edit quick-grid layout` (line 159). Restricted actor sees no Save control and the persisted quick-grid setting remains unchanged. | Same pinned W01 witness and local R4 file as row 12. | 14 |
| 14 | `SAL-015.physical_reads_writes` | Same file, `AUD-T01C-W01-0010 quick tile adds, changes quantity, and removes cart line` (line 190). Reads cart/quantity outputs and independently queries stock to show the transient cart action changes no persisted inventory. | Same pinned W01 witness and local R4 file as row 12. | 15 |
| 15 | `SAL-019.cross_module` | Same file, `AUD-T01C-W01-0033 invoice sharing sends the built PDF and changes no sale data` (line 247). A mocked OS share receives the generated PDF and an independent full business snapshot stays unchanged. | Same pinned W01 witness and local R4 file as row 12. | 16 |
| 16 | `SAL-019.restart` | Same file, `AUD-T01C-W01-0038 invoice PDF sharing works from a reopened sale` (line 287). Loads the sale from reopened SQLite and checks OS share payload/name. | Same pinned W01 witness and local R4 file as row 12. | 17 |
| 17 | `SAL-019.retry_idempotency` | Reuses W01-0033's repeated share calls and exact two OS dispatch observations. This covers app dispatch and unchanged sale rows, not printer/OS completion or deduplication policy. Keep PARTIAL under OD-010. | Same pinned W01 witness and local R4 file as row 12. | 18 |

`test/runtime_audit_m01_r4_sales_batch1_test.dart` SHA-256: `e870d974eafbe36b1f6d963dc620e4f93a9990212f34617891a45abd4c80c35b`.
`test/runtime_audit_m01_r4_expense_batch1_test.dart` SHA-256: `44f346ee8f59031380e5d30bb07f9179eb0aa1d9af388d4c002642ba6af7a137`.

No tests, analyzer, build, application, or Actions were run.

## Sub-batch 3: assignment rows 18–20

| Seq | Requirement | Reviewed candidate / result | Revision and SHA-256 | Next |
| ---: | --- | --- | --- | --- |
| 18 | `ACC-012.reversal` | Source trace at `lib/core/services/accounting_service_cash_transfers.dart:502-553` exposes `settleCheque` and `bounceCheque` pending-to-terminal transitions only; there is no cheque reversal/compensation API in the route. Owner Decision 05 applies; refer the missing recovery boundary to the central architect, keep MISSING. | R10 source commit `ca70c8a96c23209604fcbdfbe91495d8e868286a`; source not modified | 19 |
| 19 | `ACC-012.sync` | Added `full-store snapshot carries the persisted cheque identity and state` (line 1495) in `test/runtime_audit_w04_cash_cheque_behavior_test.dart`. It asserts the full-store payload carries cheque identity, pending status, notes, and amount. Current routing has `cash_accounting_delta` handling but no cheque snapshot collection; central implementation referral required. The test is `NOT_RUN` and does not establish peer delivery/isolation. | `cd4a6ee`; W04 test SHA-256 below | 20 |
| 20 | `ACC-013.reversal` | Same source boundary as row 18: bounce is one-way pending-to-bounced with no cheque reversal/compensation route. Refer to central architect under Owner Decision 05; keep MISSING. | R10 source commit `ca70c8a96c23209604fcbdfbe91495d8e868286a`; source not modified | Batch 2 row 21 |
| 21 | `ACC-013.sync` | The same full-store test (line 1495) additionally creates and bounces a cheque, then checks bounced status, persisted note, and amount in the serialized snapshot. The test is `NOT_RUN`; peer receipt/ACK and company isolation remain unverified. | `cd4a6ee`; W04 test SHA-256 below | 22 |
| 22 | `ACC-017.reversal` | Source trace of `createFixedAsset` at `lib/core/services/accounting_service_fixed_assets.dart`, together with the accounting feature routes, shows asset registration and linked accounting creation but no fixed-asset reverse/delete entry point in the source. Refer the missing recovery/compensation boundary to central under Owner Decision 05; keep MISSING. | R10 source commit `ca70c8a96c23209604fcbdfbe91495d8e868286a`; source not modified | 23 |

`test/runtime_audit_w04_cash_cheque_behavior_test.dart` SHA-256 after rows 18–21: `59aa1fd3bac613dab12e4656ac95a12ff561e5d7e5c4e4f1aba903265f460736`.

Batch 1 (rows 1–20) has candidate evidence or specific referral documented. Batch 2 rows 21–22 are in progress and both remain `NOT_RUN`; no ledger acceptance was claimed. Next assigned ID: `ACC-017.sync` (batch 2, assignment row 23). Continue with the next row without re-opening the previous row inventory.

## Sub-batch 4: assignment rows 23–27

| Seq | Requirement | Reviewed candidate / result | Revision and SHA-256 | Next |
| ---: | --- | --- | --- | --- |
| 23 | `ACC-017.sync` | Source trace: `LocalDatabaseService.phase8AccountingSnapshotTables` in `lib/core/services/local_database_service.dart:106-123` and both full snapshot/delta readers omit `fixed_assets`. Fixed-asset creation writes `fixed_assets` plus its journal; no snapshot/delta export exists for that asset record. Refer this concrete collection omission to the central architect; keep MISSING. | R10 source commit `ca70c8a96c23209604fcbdfbe91495d8e868286a`; source unchanged | 24 |
| 24 | `ACC-018.reversal` | `runFixedAssetDepreciation` in `lib/core/services/accounting_service_fixed_assets.dart:330-450` posts both a depreciation schedule row and journal. The existing generic journal reversal does not remove or compensate the schedule row or its accumulated/book-value fields; no depreciation-specific reversal route was found. Refer this accounting consistency gap to the central architect under Owner Decision 05; keep MISSING. | R10 source commit `ca70c8a96c23209604fcbdfbe91495d8e868286a`; source unchanged | 25 |
| 25 | `ACC-018.sync` | The same Phase 8 table map and `getPhase8AccountingSnapshotRows` / `getPhase8AccountingDeltaRows` omit `fixed_asset_depreciation`; the full-store payload can therefore omit schedules even when its journal is included. Central sync implementation referral; keep MISSING. | R10 source commit `ca70c8a96c23209604fcbdfbe91495d8e868286a`; source unchanged | 26 |
| 26 | `AUX-029.failure_atomicity` | Existing candidate `test/cash_phase8_integration_contract_test.dart`, `startup recovery re-queues accounting rows committed after durable cursor` (around line 230), confirms a committed delta is queued and the cursor advances. It does not inject failure into recovery or prove cursor/event atomicity under failed queue persistence. `recoverPhase8AccountingSyncAfterStartup` delegates to capture; capture persists the event before advancing the cursor. Keep PARTIAL pending a failure-injection witness; the test was not run. | R10 source commit `ca70c8a96c23209604fcbdfbe91495d8e868286a`; existing test unchanged | 27 |
| 27 | `AUX-030.concurrency` | Existing `test/runtime_audit_account_diagnostics_test.dart`, `Direct supplier save displays and copies the current synchronization trace`, verifies the view/copy wiring only. `suppliers_page.dart:550-603` clears and reads the process-global `SyncDiagnosticsLog.lines` around an async save; overlapping saves have no per-operation trace scope, so the shown/copyable lines can mix or be cleared by another operation. Refer trace correlation isolation to central; keep PARTIAL. | R10 source commit `ca70c8a96c23209604fcbdfbe91495d8e868286a`; existing test unchanged | 28 |

Rows 23–27 are documented; all remain `NOT_RUN`. No app code or central ledger was changed. Next assigned ID: `AUX-030.failure_atomicity` (assignment row 28).
