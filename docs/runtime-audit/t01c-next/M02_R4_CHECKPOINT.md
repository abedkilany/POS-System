# M02 R4 execution checkpoint

**Repository:** `abedkilany/POS-System`  
**Branch:** `audit/t01c/next/arch-m02-r4`  
**R10 base:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`  
**Prior R3 handover:** [delivery report](https://github.com/abedkilany/POS-System/blob/6f8f299bafd04e55768bb37295182a048cc38dac/docs/runtime-audit/t01c-next/M02_R3_DELIVERY.md) · [evidence register](https://github.com/abedkilany/POS-System/blob/6f8f299bafd04e55768bb37295182a048cc38dac/docs/runtime-audit/t01c-next/M02_R3_EVIDENCE_REGISTER.csv)

## R10 batch 1 — sequences 1–5

This is a static review checkpoint. All five ledger states remain as assigned, and all execution states remain `NOT_RUN`. No ledger row is promoted and no runtime result is claimed.

| Seq | Requirement | Candidate evidence reviewed | What it supports | Remaining boundary / next action |
|---:|---|---|---|---|
| 1 | `SEC-014.physical_reads_writes` | `test/runtime_audit_w16_security_accounts_test.dart`, selectors `AUD-T01C-M02-SEC-014-PH-01`; R4 commit `565a1e47b6fc5f855b8e127bf8c4ae492a488d92`; SHA-256 `4bba39223e389723696d6c486e36b5cdd624d28f92b1c63b287d96f3493575aa` | New authored witness writes client identity and suspension keys, then independently reads `settings` and `local_key_values` rows and compares both mirrors. | It covers the local durable projection. The indexed LoginGate `syncNow` request/response and remote physical I/O are not asserted; retain the partial boundary and continue with a controlled receiver witness when feasible. |
| 2 | `SEC-014.restart` | Same file/commit/hash; selector `AUD-T01C-M02-SEC-014-R-01` | New authored witness closes/reopens the validated SQLite fixture, initializes a fresh AppStore and checks client/suspended/reason state plus a fresh SQLite row. | It does not drive the LoginGate resume button or a peer response; keep that transport boundary open. |
| 3 | `SET-012.sync` | Pinned witness `test/runtime_audit_w15_device_policy_test.dart`, revision `b928bdd2769aeb6673da9c183ed1074743c2dc24`, SHA-256 `e79e5d772c6a98c0d33770c0db9ee2f1a2284832f46e62528ebe774b37b3dab0`, selector `AUD-T01C-W15-009 persisted invoice print settings select configured output` | Concurrent identical profile writes, reload, real PrintService selection and a persisted store-profile sync payload are asserted. | This is local persisted/outbox evidence, not peer receipt/ACK or remote application. Keep the transport-scoped row partial. |
| 4 | `SET-015.sync` | Same pinned file/revision/hash, selector `AUD-T01C-W15-008 negative-cash setting gates the real cash outflow policy hook` | Profile sync payload and AccountingService policy consumer are checked across reload, then concurrent policy writes are followed by a durable reload. | No remote receiver/ACK is observed. Keep the transport-scoped row partial. |
| 5 | `BAR-002.failure_atomicity` | Pinned witness `test/runtime_audit_w10_barcode_test.dart`, revision `620119fe8537f593e0114be9d721182b243aec1d`, SHA-256 `3b9c65bed6e3040f7d622bc48a46ab67871670dba575d8d8668e7dd772ae120f`, selector `barcode print settings reject a missing required date` | The invalid required-date path leaves the two date preferences absent. | This is pre-write validation, not a late failure across sequential preference/logo writes and print dispatch. No assertion establishes a rolled-back postimage; keep partial and continue with the next assigned axis. |

The two `SEC-014` declarations were added in this branch and statically inspected. Tests were not run, as R10 prohibits test execution. Their exact source lines are 946–979 and 981–1011 in the referenced file.

## Resume point

Batch 1 sequences 1–5 are reviewed. The next assigned axis is sequence 6, `BAR-002.physical_reads_writes`, in R10 batch 1. Continue in assignment order, commit reviewed work in groups of 5–10 IDs, and after every push append the new IDs, witness paths/selectors/revisions/SHA-256, remaining boundaries and next sequence here. Preserve each status as not accepted until central review.

## Execution constraints

No tests, analyzer, build, application, or Actions were run. No application code or central ledger was edited. No merge to `main` or another architect branch was made.

## R10 batch 1 — sequences 6–10

| Seq | Requirement | Candidate evidence reviewed | What it supports | Remaining boundary / next action |
|---:|---|---|---|---|
| 6 | `BAR-002.physical_reads_writes` | `test/runtime_audit_w10_barcode_test.dart`, revision `620119fe8537f593e0114be9d721182b243aec1d`, SHA-256 `3b9c65bed6e3040f7d622bc48a46ab67871670dba575d8d8668e7dd772ae120f`, selector `barcode print settings load saved dates and price option after store reload` | Persists label date/price preferences, initializes a fresh AppStore and observes the loaded print options in the actual labels UI. | Covers preference read after reload; it does not assert the generated print artifact or logo file I/O. Preserve this scope. |
| 7 | `INV-002.failure_atomicity` | `test/runtime_audit_w11_stock_expiry_test.dart`, revision `637081c527aded0938d048648c3e806bc5574b68`, SHA-256 `78d1f825183c82071da008ca2af1d524aabd0915cb5344699a6b50fa5df9b39c`, selector `AUD-T01C-W11-INV002-PERMISSION: sale warehouse setting requires settings access` | A denied actor cannot change the cached sale warehouse value. | The selector has no injected SQLite failure and no independent durable read, despite the nearby declaration comment. It does not establish write-failure atomicity. Keep open; exact operation is `setSaleWarehouseId`, next evidence must compare cache and durable settings after a rejected write. |
| 8 | `INV-007.failure_atomicity` | Same W11 file/revision/hash, selector `AUD-T01C-W11-INV006-007-REVERSAL: waste reversal restores stock once` | Successful reversal restores stock, records one reversal row and one sync event, and repeated/concurrent reversal does not duplicate the effect. | No injected persistence-stage failure or failed-operation pre/postimage is asserted. Keep open; continue to next axis without waiting for a new failure seam. |
| 9 | `PRD-016.failure_atomicity` | `test/runtime_audit_t01c_m02_w1_product_price_override_update_failure_atomicity_test.dart`, revision `30bd0f0a458b85f81bc51f0440453a463ea643f2`, SHA-256 `213c784f44e7f2bba916943838dbceb9486ae91668f4e58d94001fafaf9e941e`, selector `AUD-T01C-M02-W1-PRD-016-FA-02 failed existing override update preserves old SQLite row while cache advances` | A trigger rejects the durable insert; the test compares the stale durable row, updated cache value and product-row cardinality. This is a direct failure witness. | It demonstrates cache/SQLite divergence, not rollback or compensation; retain the existing `PARTIAL` boundary. No app change is in M02 scope. |
| 10 | `PRD-017.failure_atomicity` | `test/runtime_audit_w10_pricing_test.dart`, revision `620119fe8537f593e0114be9d721182b243aec1d`, SHA-256 `cfd81c427f2f8f733fb7faef4e50e0c0cb3f410a44d7281b1c321b4fb2f8608d`, selector `currency override update and removal preserve the base tier` | Normal create/update/removal, independent SQLite rows, concurrency and reload are asserted for the override. | No removal-write failure is injected. This candidate does not establish failure atomicity for `Remove currency price override`; keep open and continue. |

## Resume point

R10 batch 1 sequences 1–10 have been reviewed and checkpointed. Next is sequence 11, `PRD-020.concurrency`. The row-level source/evidence distinctions above are review findings only; no status changed and no test was run.

## R10 batch 1 — sequences 11–15

| Seq | Requirement | Candidate evidence reviewed | What it supports | Remaining boundary / next action |
|---:|---|---|---|---|
| 11 | `PRD-020.concurrency` | `test/runtime_audit_w10_pricing_test.dart`, revision `620119fe8537f593e0114be9d721182b243aec1d`, SHA-256 `cfd81c427f2f8f733fb7faef4e50e0c0cb3f410a44d7281b1c321b4fb2f8608d`, selector `supplier price update retains a history step and deleting one supplier does not delete another` | It concurrently creates separate supplier-price rows, replays one supplier write, independently reads SQLite, and checks history/isolation. | It does not overlap updates to the same supplier-price identity or compare all final durable rows after same-row contention. Keep partial; next witness must target repeated/concurrent update of one ID. |
| 12 | `PRD-020.failure_atomicity` | Same pinned pricing witness. | It shows normal update history, invalid-value rejection, persisted rows, sync rows and reload. | No storage-stage failure is injected; cache/SQLite/outbox behavior after failure is unknown. Keep partial. |
| 13 | `PRD-021.failure_atomicity` | Same pinned pricing witness. | It shows successful supplier-price deletion, independent supplier preservation, repeated deletion and reload. | No rejected delete write is observed. Keep partial; preserve the preimage and all queue effects in a late-failure witness. |
| 14 | `PRD-023.retry_idempotency` | Same pinned pricing file, selector `price list preview requires a field and reads selected tier values`. | Reopening a preview retains chosen fields and reads selected price tiers. | The selector does not print a price list or observe a print receipt/artifact, and has no stable print replay identity. Keep partial; the print-side effect remains unproven. |
| 15 | `PRD-024.failure_atomicity` | Same pinned pricing file, selector `quick product assignment recovers from malformed saved grid data`. | Malformed saved grid JSON is tolerated and a product can be assigned once to the recovered grid. | The product/grid cross-write is not fault-injected, and the final grid is read from the cache rather than an independent SQLite postimage. Keep partial. |

## Resume point

R10 batch 1 sequences 1–15 are now reviewed. Next is sequence 16, `SET-001.sync`. Existing candidate evidence cannot be promoted by this pass; all statuses remain unaccepted and `NOT_RUN`.

## R10 batch 1 — sequences 16–20

| Seq | Requirement | Candidate evidence reviewed | What it supports | Remaining boundary / next action |
|---:|---|---|---|---|
| 16 | `SET-001.sync` | `test/runtime_audit_w14_store_currency_test.dart`, revision `dc015c3112b3f4bc8c9a7420fe483de9cec566f9`, SHA-256 `608715e4badae6f405aac4238ddff834d1f02e1c785ff622d7d23d9d8482539f`, selector `AUD-T01C-W14-SET-001-RI-01 ... replaying setup identity keeps the same effective identity` | Repeated setup identity leaves one effective identity after reload and does not emit a duplicate local identity event. | It does not inspect the transport/device-state projection expected by the indexed sync basis. Keep partial; continue with exact persisted SyncDeviceStateStore and consumer assertions if feasible. |
| 17 | `SET-004.concurrency` | Same pinned W14 file/revision/hash, selector `concurrent edits preserve one complete profile snapshot` | Two overlapping profile writes are followed by a reload; the durable winner has a coherent legal-name/logo/branch/rate/numbering/currency field set. | It checks correlated snapshots but does not exercise the SettingsPage action itself or every indexed concurrent edit. Retain scoped partial evidence. |
| 18 | `SET-005.invalid_boundary` | `test/runtime_audit_t01c_m02_w3_currency_decimal_ui_boundary_test.dart`, revision `30bd0f0a458b85f81bc51f0440453a463ea643f2`, SHA-256 `056aa2c7054f2c8a24bef7c528fe4f7c17a1a0435bdd84d1144f2f4aa2c7e1df`, selector `AUD-T01C-M02-W3-SET-005-I-02 currency decimal range is clamped through settings UI and persisted` | The UI clamps currency decimal counts 7 and 8 to 6 and reads the KWD profile row from SQLite. | The requirement description is “Edit organization branding”; this witness tests currency decimal range. The semantic mismatch means it cannot support this axis. Leave open and continue. |
| 19 | `SET-007.concurrency` | Pinned W14 file/revision/hash and shared selector `concurrent edits preserve one complete profile snapshot` | The candidate includes an exchange-rate edit in one concurrent profile value and confirms the surviving rate after reload when that value wins. | It does not guarantee that the exchange-rate branch wins, nor compare event/outbox cardinality or all final projections. Keep scoped/partial. |
| 20 | `SET-008.concurrency` | Same pinned W14 file/revision/hash and shared selector. | The candidate includes document numbering in one concurrent profile value and confirms the prefix after reload when that value wins. | It does not guarantee that branch wins or independently inspect each persisted mirror/outbox effect. Keep scoped/partial. |

## Batch 1 complete

R10 batch 1 sequences 1–20 are reviewed and the row-level checkpoint is complete. No row is accepted here. Next is batch 2 sequence 21, `SET-008.cross_module`. Continue assignment order.

## R10 batch 2 — sequences 21–25

| Seq | Requirement | Candidate evidence reviewed | What it supports | Remaining boundary / next action |
|---:|---|---|---|---|
| 21 | `SET-008.cross_module` | `test/runtime_audit_w14_store_currency_test.dart`, revision `dc015c3112b3f4bc8c9a7420fe483de9cec566f9`, SHA-256 `608715e4badae6f405aac4238ddff834d1f02e1c785ff622d7d23d9d8482539f`, selector `posted sales freeze store configuration used at posting` | A downstream posting operation captures configured store numbering/profile fields at the operation boundary. | The shared candidate also exercises legal/branch/currency profile, and not every document numbering consumer. Retain the exact local posting scope. |
| 22 | `SET-015.concurrency` | `test/runtime_audit_w15_device_policy_test.dart`, revision `b928bdd2769aeb6673da9c183ed1074743c2dc24`, SHA-256 `e79e5d772c6a98c0d33770c0db9ee2f1a2284832f46e62528ebe774b37b3dab0`, selector `AUD-T01C-W15-008 negative-cash setting gates the real cash outflow policy hook` | Two overlapping profile writes are followed by reload and a live AccountingService policy check. | It does not assert every competing completion outcome or outbox cardinality. Keep partial. |
| 23 | `SET-022.concurrency` | W14 pinned file/revision/hash, selector `concurrent edits preserve one complete profile snapshot` | The concurrent winner/loser profile snapshots cover default invoice currency along with other settings. | The evidence is conditional on which write wins and does not assert the enabled-currency collection or exact sync consumer. Keep scoped/partial. |
| 24 | `AUX-061.failure_atomicity` | `test/runtime_audit_w16_security_accounts_test.dart`, R4 revision `565a1e47b6fc5f855b8e127bf8c4ae492a488d92`, SHA-256 `4bba39223e389723696d6c486e36b5cdd624d28f92b1c63b287d96f3493575aa`, selector `AUD-T01C-W16-AUX-061 incomplete direct bootstrap clears remembered login on restart` | Incomplete Direct bootstrap clears remembered session state on restart while preserving user data. | No injected startup write failure or comparison of memory/SQLite/session/outbox preimages exists. Keep missing; record it and continue. |
| 25 | `BAR-004.concurrency` | No pinned witness in the R10 ledger. Indexed source route: `products_page_methods_03.dart` barcode generation; base/extra-unit and purchase quick-form callers. | Source inspection identifies several entry points that share barcode-generation behavior. | No witness establishes overlap outcomes or uniqueness across those callers. No controlled generator seam is identified in the current candidate material; classify as an exact source/test seam gap and continue to `INV-002.sync`. |

## Resume point

R10 batch 2 sequences 21–25 are reviewed. Next is sequence 26, `INV-002.sync`. Row 25 remains a source/test seam gap, not a queue stop.

## R10 batch 2 — sequences 26–30

| Seq | Requirement | Candidate evidence reviewed | What it supports | Remaining boundary / next action |
|---:|---|---|---|---|
| 26 | `INV-002.sync` | Source `lib/data/app_store_core_loading.dart`, `setSaleWarehouseId`, lines 552–562 at R10 base `ca70c8a96c23209604fcbdfbe91495d8e868286a` | The method checks settings permission and persists the selected warehouse key through `LocalDatabaseService.setString`. | The bounded method has no direct sync-event/outbox call. No approved transport contract or pinned consumer witness is attached. Keep missing and refer the local-only versus cross-device expectation to central contract review; continue. |
| 27 | `SEC-014.concurrency` | New local projection test at R4 commit `565a1e47b6fc5f855b8e127bf8c4ae492a488d92`, SHA-256 `4bba39223e389723696d6c486e36b5cdd624d28f92b1c63b287d96f3493575aa`; source `login_gate_page.dart` lines 224–227 and `login_gate_page_methods_01.dart` lines 67–93 | The UI disables the resume action while `_checkingSuspension` is true; the authored tests cover only durable local state. | No pending controlled sync response test asserts one in-flight request, final UI state and all session/SQLite outcomes. Keep missing; continue. |
| 28 | `SEC-014.failure_atomicity` | Source LoginGate route above; new SEC-014 local persistence tests are adjacent evidence only. | The resume action awaits `activeEngine(...).syncNow()` and reports result or thrown error. | No controlled failure at push/pull/ACK boundaries compares memory, SQLite and pending queue/peer state. Keep missing; continue. |
| 29 | `SEC-014.retry_idempotency` | Source LoginGate route above; no pinned resume retry witness in the assigned row. | The UI permits a later attempt after the in-flight flag clears. | There is no stable request identity or observed receiver-side dedupe/cardinality in the current evidence. Keep missing; continue. |
| 30 | `SEC-014.sync` | Source LoginGate route above; R4 local-only SEC-014 witness does not invoke `syncNow()`. | The operation delegates to the active transport and uses its result to show resumed/still-suspended feedback. | No test observes exact transport payload, receiving Host state or ACK. Keep missing; obtain a controlled Direct peer receiver fixture for a future focused witness. |

## Resume point

R10 batch 2 sequences 21–30 are reviewed. Next is sequence 31, `AUX-063.cross_module`. The cross-device SEC-014 assertions remain absent, but that gap does not stop the queue.

## R10 batch 2 — sequences 31–35

| Seq | Requirement | Candidate evidence reviewed | What it supports | Remaining boundary / next action |
|---:|---|---|---|---|
| 31 | `AUX-063.cross_module` | R10-base test `test/unified_batch_phase4_test.dart`, SHA-256 `7c05c8147d37755c4923577cc9f1e5d6ac57b9f9c2011a8bd85703a60d02f85a`; selectors `phase 4 closes non-expiry inventory into Unified Batch idempotently` and `phase 4 production source locks costing and values inventory by batch` | The service cutover joins inventory batches/balances, cost history, costing lock and migration marker. | These tests call the closure service directly, not the startup migration wrapper at `app_store_startup_migrations.dart:73–105`. Keep partial and continue. |
| 32 | `AUX-063.failure_atomicity` | Same phase-4 test file/hash; selector `phase 4 can participate in an outer snapshot transaction rollback` | An outer SQLite transaction rollback removes a staged probe and rejects an invalid closure. | It does not assert startup `markBlocked`, in-memory costing state, and every migration/cutover/outbox postimage under the same injected failure. Keep partial. |
| 33 | `AUX-063.normal` | Same phase-4 file/hash; selector `phase 4 closes non-expiry inventory into Unified Batch idempotently` | Direct closure creates cutovers, inventory batch balances, one open costing-history row, `inventory_costing_method_v1=batch`, and a stable closure timestamp. | The source-indexed startup/background invocation is not driven. Keep partial. |
| 34 | `AUX-063.physical_reads_writes` | Same phase-4 file/hash; same normal closure selector with independent SQL reads of cutovers, balances, setting, history and migration metadata. | Independent SQLite queries observe the service’s durable rows and quantities. | Startup wrapper writes/error state and the application-visible projection are not compared. Keep partial. |
| 35 | `INV-003.invalid_boundary` | R10-base test `test/runtime_audit_stock_settings_test.dart`, SHA-256 `5015a8308d37948e290339ffc992c1b76d10da86ebd8c5a8847f88032b41377a`, selectors `default costing uses Unified Batch and repeated selection is stable` and `costing-method transitions persist one active history row and close the prior row` | The typed `InventoryCostingMethod` values can transition and repeated selection is stable. | No unsupported/raw persisted method boundary is asserted; the public setter takes the closed enum and the requirement lists no direct UI caller. Keep partial pending a precise invalid-input contract; continue to retry/idempotency. |

## Resume point

R10 batch 2 sequences 21–35 are reviewed. Next is sequence 36, `INV-003.retry_idempotency`. The phase-4 evidence is concrete at the direct service boundary; the separate startup wrapper gap remains explicit.

## R10 batch 2 — sequences 36–40

| Seq | Requirement | Candidate evidence reviewed | What it supports | Remaining boundary / next action |
|---:|---|---|---|---|
| 36 | `INV-003.retry_idempotency` | R10-base test `test/runtime_audit_stock_settings_test.dart`, SHA-256 `5015a8308d37948e290339ffc992c1b76d10da86ebd8c5a8847f88032b41377a`, selector `default costing uses Unified Batch and repeated selection is stable` | Reapplying the same typed costing method leaves method history cardinality unchanged. | This is local setter replay only; no sync/outbox replay semantics or raw stored-method recovery are asserted. Keep partial. |
| 37 | `INV-019.reversal` | R10-base test `test/runtime_audit_w12_counts_transfers_test.dart`, SHA-256 `f132b58cf41f8e66481ed9c7a15f0447d3f97cacdc485372b49e39fd5b58995f`, selector `AUD-T01C-W12-010 editing a transfer replaces its effects at the expected version` | Editing a one-line posted transfer creates reversal movements, restores/reapplies warehouse quantities, preserves one expected version and emits a posted-edit sync event. | This supplies the single-line transfer reversal parent path described in the requirement. It does not claim user-visible acceptance beyond that path; evidence is concrete and remains `NOT_RUN`. |
| 38 | `PRD-001.retry_idempotency` | Source `lib/data/app_store_catalog_parties_expenses.dart`, `addOrUpdateProduct`, R10 base; nearby concrete catalog witness `test/runtime_audit_product_catalog_test.dart`, SHA-256 `05ceaacc38424f109a81690fa575eed43decdad5034543c2a2007e30ee49ade3` is normal create/update coverage only. | Repeated use of the same product ID follows the update branch and retains one catalog identity. | The method records a new `update` sync change on each replay and exposes no stable create-intent key; no exact replay test is pinned. Keep partial and refer replay semantics/cardinality to central contract review. |
| 39 | `PRD-012.failure_atomicity` | Source `lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:379–456`; normal replacement witness in `test/runtime_audit_product_catalog_test.dart`, SHA-256 `05ceaacc38424f109a81690fa575eed43decdad5034543c2a2007e30ee49ade3` | The normal unit/category replacement updates product references and then soft-deletes the catalog item. | The method mutates cache and records sync changes before awaited `_saveDirty`; the reviewed test has no injected durable-write failure. This is a concrete source-level partial-write defect candidate, referred to central architect; keep partial and proceed. |
| 40 | `PRD-015.retry_idempotency` | R10-base test `test/runtime_audit_pricing_test.dart`, SHA-256 `78d76ecfcec67295db7ea9b306bc6e171d75e602c2402f321ecc0e64c5f3da46`, selector `bulk adjustment deduplicates IDs and preserves other price lists`; source `app_store_pricing_costing.dart:308–470` | One invocation deduplicates product IDs and records a batch of changed prices/history. | Each call creates a fresh microsecond batch ID, so repeating the same percentage applies a second adjustment; the supported replay contract is not specified. Keep partial and refer the idempotency policy question to the central contract queue. |

## Resume point

R10 batch 2 sequences 21–40 are reviewed. Next is sequence 41, `SEC-011.failure_atomicity`. A concrete transfer reversal witness was found; the product replay and replacement failure boundaries remain open and do not stop the next rows.

## R10 batch 3 — sequences 41–43

| Seq | Requirement | Candidate evidence reviewed | What it supports | Remaining boundary / referral |
|---:|---|---|---|---|
| 41 | `SEC-011.failure_atomicity` | `test/runtime_audit_w16_security_accounts_test.dart`, R4 test commit `0ebeeff8aaab9c7d40a489f5833112b4e3c506a7`, SHA-256 `4bba39223e389723696d6c486e36b5cdd624d28f92b1c63b287d96f3493575aa`, selector `AUD-T01C-W16-SEC-011 recovery rejects malformed identity before local mutation` | Invalid recovery identity is rejected before the cached store ID changes. | No late SQLite failure is injected and no remote/local postimage is compared. Keep partial. |
| 42 | `SEC-012.failure_atomicity` | Same W16 pinned file/commit/hash; selector `AUD-T01C-W16-SEC-012 owner password UI authorizes before remote and local update` | Authorization denial causes no remote call; a controlled remote success changes the local owner credential. | No failure between remote success and local SQLite/secret persistence is injected; no compensation or secure-storage postimage is shown. Keep partial. |
| 43 | `SEC-013.failure_atomicity` | The R10 ledger names `test/runtime_audit_t01c_m02_w1_registration_local_failure_atomicity_test.dart` but has no witness revision; that file is absent at R10 base. Reviewed source: `login_gate_page_methods_02.dart:193–220` and `app_store_access_auth.dart:336–412`. | The registration flow caches the successful remote result before local recovery. Local recovery mutates `_appIdentity` before writing `app_identity_v1`, then provisions the owner and saves users/state. The registered failure description says local identity persistence failure leaves changed memory/token cache but no durable identity/owner. | The referenced test is not present in this R10 tree, so the claim is not independently pinned here. This is a precise split-write defect candidate; refer it to the central architect, keep partial, and do not edit app code in M02. |

## R10 M02 assignment complete

All 43 assigned IDs (batch 1: 1–20; batch 2: 21–40; batch 3: 41–43) have a row-level review disposition above. The branch adds two focused SEC-014 local persistence/restart test declarations and identifies existing exact pinned witnesses where available. Unpinned/mismatched evidence, source-level splits, and contract gaps are separately stated. No R10 status is marked accepted; all runtime execution remains `NOT_RUN`. Central review is still required.

No tests, analyzer, build, app, or Actions were run. No Pull Request was opened. No central ledger or application code was edited; no merge to `main` or another architect branch was made.
