# T01c project management checkpoint — 2026-12-26 (reconciled)

Status: OPEN / RESUMED. All execution NOT_RUN. The canonical central ledger now includes the complete owning rows from the three verified manager heads. See [RECONCILIATION_REPORT_2026-12-26.md](RECONCILIATION_REPORT_2026-12-26.md) for provenance, limitations, and corrections.

| Scope | Total | Accepted | Partial | Missing | Blocked | Open |
|---|---:|---:|---:|---:|---:|---:|
| Central unassigned | 1249 | 1249 | 0 | 0 | 0 | 0 |
| M01 | 899 | 796 | 37 | 51 | 15 | 103 |
| M02 | 644 | 514 | 86 | 26 | 18 | 130 |
| M03 | 636 | 453 | 128 | 45 | 10 | 183 |
| Total | 3428 | 3012 | 251 | 122 | 43 | 416 |

Coverage 87.86%. The 928 previously unintegrated static acceptances are now represented in the central documentation ledger. Eight subsequent independent static acceptances have been recorded in central batches 01–03; no runtime acceptance is claimed. The M03 discrepancy is explained by 231 unassigned accepted keys included in the old original scope and 104 tracked keys excluded (37 open). The five M02 broken locators were repaired against exact matching stored SHA-256 and selectors. M01's archive contains 12 duplicate blobs and two different versions to delta-review before new work. There are 298 historical partial dispositions, none approved closed; 72 remaining mandatory rows are flagged historical planning gaps.

## Resume and limits

See [gap-triage.csv](gap-triage.csv) for all 416 open mandatory keys and provisional classification. The owner authorized continuation of the three existing managers. Remote publications are observed; actual live processes are not independently verified. Requested model gpt-6-luna/high; actual runtime configuration unverified.

Preserve all 17 current branches and 53 archived tags. The original manager snapshots are preserved at the refs in the reconciliation report; manager branches have continued independently. This reconciliation does not materialize all test files on the central branch, change application/test code, run tests, analyzer, build, app, Actions, merge to main, or claim phase closure. Follow T01c → T02 → T03 → T04 → T05, with separate authorization for execution or implementation work.


## Central acceptance batch 01 — 2026-12-26

Owner authorized independent static acceptance of `SAL-016.restart` and `SYS-017.invalid_boundary` after exact source/selector and full-file SHA-256 review. See [CENTRAL_ACCEPTANCE_BATCH_01_2026-12-26.json](CENTRAL_ACCEPTANCE_BATCH_01_2026-12-26.json). Current central ledger: 3,428 unique requirements; 3,006 accepted statically, 257 PARTIAL, 122 MISSING, 43 BLOCKED, 422 open (87.69%). Manager remaining: M01=107, M02=132, M03=183. All execution remains NOT_RUN. AUX-033.invalid_boundary and AUX-069.retry_idempotency remain open pending corrected witnesses. The owner resumed managers; remote publishing activity observed, actual live runtime/model settings unverified. No production/test code changes, execution, branch merges or phase closure.

## Central acceptance batch 02 — 2026-12-26

Owner authorized independent static acceptance of `AUX-074.invalid_boundary` after exact source/selector and full-file SHA-256 review. See [CENTRAL_ACCEPTANCE_BATCH_02_2026-12-26.json](CENTRAL_ACCEPTANCE_BATCH_02_2026-12-26.json). Current ledger: 3,428 unique requirements; 3,007 accepted statically, 256 PARTIAL, 122 MISSING, 43 BLOCKED, 421 open (87.72%). Manager remaining: M01=106, M02=132, M03=183. CSH-012.failure_atomicity, AUX-033.invalid_boundary and AUX-069.retry_idempotency remain open pending targeted corrections. All execution remains NOT_RUN; no production/test code changes, execution, branch merges or phase closure.

## Central acceptance batch 03 — 2026-12-26

Owner authorized independent static review of 12 manager proposals: five accepted (`EXP-010.concurrency`, `EXP-011.concurrency`, `SUP-005.invalid_boundary`, `INV-027.concurrency`, `PRD-025.sync`), seven held open with specific corrections/decision requirements. See [CENTRAL_ACCEPTANCE_BATCH_03_2026-12-26.json](CENTRAL_ACCEPTANCE_BATCH_03_2026-12-26.json). Current ledger: 3,428 unique requirements; 3,012 accepted statically, 251 PARTIAL, 122 MISSING, 43 BLOCKED, 416 open (87.86%). Manager remaining: M01=103, M02=130, M03=183. All execution remains NOT_RUN. No production/test code changes, execution, merge or phase closure. M01 and M03 resume under revised exit gates, with existing workers and ownership.

## Central acceptance batch 04 — 2026-12-26

Owner authorized static acceptance: `SET-022.invalid_boundary`, `SET-015.invalid_boundary`. See [CENTRAL_ACCEPTANCE_BATCH_04_2026-12-26.json](CENTRAL_ACCEPTANCE_BATCH_04_2026-12-26.json). Current ledger: 3,428 unique requirements; 3,014 accepted statically, 249 PARTIAL, 122 MISSING, 43 BLOCKED, 414 open (87.92%). Manager remaining: M01=103, M02=128, M03=183. All execution remains NOT_RUN; managers remain paused. Two remaining M02 proposals and nine M01/M03 proposals are under targeted architect correction.


## Central acceptance batch 05 — 2026-12-27

Owner authorized review of the eleven held architect proposals. Eight accepted as scoped static witnesses (NOT_RUN) after independent source/selector and full-file SHA-256 review: `SAL-004.physical_reads_writes`, `CSH-012.failure_atomicity`, `DLV-004.concurrency`, `INV-009.failure_atomicity`, `INV-030.restart`, `AUX-031.normal`, `AUX-031.invalid_boundary`, `AUX-033.invalid_boundary`. Two witnesses received test-only event-loop/fixture cleanup corrections at 6aa85ec5f571c6071fb00f1bdab0b0b4ec9e00ed. See [CENTRAL_ACCEPTANCE_BATCH_05_2026-12-27.json](CENTRAL_ACCEPTANCE_BATCH_05_2026-12-27.json). Current ledger: 3,428 mandatory keys, 3,022 ACCEPTED_NOT_RUN (88.16%), 242 PARTIAL, 121 MISSING, 43 BLOCKED, 406 open. M01=100, M02=126, M03=180. Three Direct obligations remain held, not accepted: AUX-069.retry_idempotency, AUX-078.normal, AUX-078.physical_reads_writes. No manager/worker resumption, no production branch merge, no tests/analyzer/build/Actions. Phase OPEN.

## 2026-12-27 — Central acceptance batch 06

- Previous central head: a03fe55a42a6f00d08a932185da772f77284e3f8; source/witness revision: 653933ee4eca898751d62f4f1a7e0b970c77872e.
- Accepted statically: AUX-069.retry_idempotency, AUX-078.normal, AUX-078.physical_reads_writes. All 11 previously targeted obligations now ACCEPTED_NOT_RUN; zero held in that batch.
- The Direct entitlement endpoint is supported and uses a separate HTTP client; corrected earlier retired-transport assumption. Scoped fix ensures a thrown session refresh does not suppress fallback. Two controlled HTTP widget regression witnesses; no live server certification.
- Canonical scope: 3025/3428 accepted (88.24%); 403 open (240 PARTIAL, 120 MISSING, 43 BLOCKED). M01 100, M02 126, M03 177. Historical planning remains separately tracked. T01c OPEN; all execution NOT_RUN.
- Next: three separately scoped architects from the central checkpoint, one per tracking_manager, isolated branches; produce reviewed witness proposals and blocker evidence without overwriting the central ledger. Do not resume previous managers or workers. No tests, analyzer, build, app, Actions or main merge.
- Decision artifact: CENTRAL_ACCEPTANCE_BATCH_06_2026-12-27.json.

## 2026-12-27 — Central remediation batch 07

- Owner D01–D09 approved for 76 keys, recorded at ac5dc64f2d0ebd18aa211169ebca542cd9702731; decisions do not close cases.
- Source fixes: sales permissions 6d36e1949877f5cd12083fa053478f7210e6c537; accounting audit atomicity and aging cutoff 9d50fb206e0c16d165d8de180b78ab718cc3ddc2. 15 scoped M01 keys accepted NOT_RUN (3 sales permissions, 9 local audit failure-atomicity keys, 1 period boundary, 2 aging reversal axes). No general sync or full runtime certification.
- Reverified all 22 M03 cited provenance exceptions at the original pinned revisions; source available, existing hashes match; corrected selector/line and filled missing hashes. No M03 status promotion.
- Remaining {"M01":85,"M02":126,"M03":177}; canonical 3040/3428 accepted (88.6814%), 388 open (236 PARTIAL, 120 MISSING, 32 BLOCKED). All execution NOT_RUN. No old workers resumed; no tests/analyzer/build/app/Actions/main merge.
- Work routing is historical at R2; use current gaps/requirements, owner decision artifact and batch 07. Next review other test-only and repair candidates; coordinate common source ownership before parallel work.

## 2026-12-27 — Central remediation batch 08

- Source/witness commit: 635c98bf39b11dfda46f5bdfe6c88953474ec0f6; parent and child count-draft writes are transacted before publishing AppStore cache, revision or notifications. Local count mutations are serialized; concurrent creation is additionally checked in the database transaction. Five scoped M02 keys accepted NOT_RUN: INV-012.concurrency, INV-012.failure_atomicity, INV-013.failure_atomicity, INV-014.failure_atomicity, INV-017.failure_atomicity.
- Witnesses inject a child insert fault and assert unchanged parent/child, memory, revision, notifications, stock, ledger, audit and sync tables; retry after removing the fault. No runtime PASS or certification of distributed concurrency, legacy backend or approval/reversal failure atomicity.
- Canonical: 3045/3428 accepted (88.8273%); 383 open (231 PARTIAL, 120 MISSING, 32 BLOCKED). M01=85, M02=121, M03=177. All execution NOT_RUN. No tests, analyzer, build, app, Actions, main merge or worker resumption.
- See CENTRAL_ACCEPTANCE_BATCH_08_2026-12-27.json and R4_REMEDIATION_ROUTING_2026-12-27.csv. Continue from this central branch; preserve all historical witnesses and pending decisions.

## 2026-12-27 — Central remediation batch 09

- Source/witness commit: 23a6f79b446404d03a00a15fbc5125124b55cf68. SQLite warehouse create and open manufacturing edit now transact the business row, sync event, pending row, queue and durable sequence before publishing local cache. Local creation/edit requests are serialized; warehouse duplicate and manufacturing terminal status guards are rechecked against SQLite.
- Two scoped M02 keys accepted NOT_RUN: MFG-006.failure_atomicity, INV-001.failure_atomicity. Direct-host test fixture injects four separate insertion failures, asserts unchanged local and durable snapshots, and retries to one matching persisted change and queue. No runtime PASS, remote-peer delivery, legacy-backend or cross-lifecycle concurrency certification. MFG-006.retry_idempotency remains PARTIAL; W13 event-count oracle corrected to four distinct successful edits without claiming stable request replay.
- Canonical: 3047/3428 accepted (88.8856%); 381 open (230 PARTIAL, 120 MISSING, 31 BLOCKED). M01=85, M02=119, M03=177. All execution NOT_RUN. No tests, analyzer, build, app, Actions, main merge or worker resumption.
- See CENTRAL_ACCEPTANCE_BATCH_09_2026-12-27.json and R5_REMEDIATION_ROUTING_2026-12-27.csv. Continue from central branch, preserve all historical witnesses and pending decisions.

## 2026-12-27 — Central remediation batch 10

- Source/witness commit: 471dfcc0cd460c57195fad05418b1623c7b5eb8b. Assistant conversation/first or appended turn commit together in SQLite; scalar settings and compatibility mirror commit together; five automatic local backup preferences use a staged atomic batch. Diagnostics cleanup/clear require maintenance.manage; Drive credential import requires backup.manage and rechecks permission after picker return.
- Six scoped M03 keys accepted NOT_RUN: AUX-045.failure_atomicity, AUX-006.failure_atomicity, SYS-038.failure_atomicity, SYS-027.failure_atomicity, AUX-040.permissions, SYS-041.permissions. Authored independent durable/cache/permission witnesses including injected failures and positive retries. No runtime PASS; no live Google/provider access, other admin audit stages, web/legacy atomicity or distributed sync/restore certification.
- Canonical: 3053/3428 accepted (89.0607%); 375 open (224 PARTIAL, 120 MISSING, 31 BLOCKED). M01=85, M02=119, M03=171. All execution NOT_RUN. No tests, analyzer, build, app, Actions, main merge or worker resumption.
- See CENTRAL_ACCEPTANCE_BATCH_10_2026-12-27.json and R6_REMEDIATION_ROUTING_2026-12-27.csv. Continue from central branch, preserve all historical witnesses and pending decisions.

## 2026-12-27 — Central remediation batch 11

- Source/witness commit: 3050a9c83ba8a12a1718dc84681a21b7ea8b38c5. Invalid local identity clear, stale in-progress recovery and loader outbox reconciliation stage changed rows/IDs and publish only after SQLite commit; related deletes are transacted, unrelated history and sequence are not rewritten. Maintenance calls serialize with each other.
- Three scoped M03 keys accepted NOT_RUN: SYS-023.failure_atomicity, AUX-059.failure_atomicity, AUX-082.failure_atomicity. Independent authored witnesses inject SQLite aborts, compare durable and app-visible state, then retry. Other sync paths, cross-path/distributed concurrency and non-SQLite atomicity are not certified. AUX-065 and AUX-066 remain open.
- Canonical: 3056/3428 accepted (89.1482%); 372 open (222 PARTIAL, 120 MISSING, 30 BLOCKED). M01=85, M02=119, M03=168. All execution NOT_RUN. No tests, analyzer, build, app, Actions, main merge or worker resumption.
- See CENTRAL_ACCEPTANCE_BATCH_11_2026-12-27.json and R7_REMEDIATION_ROUTING_2026-12-27.csv. Continue from central branch; preserve prior witnesses and pending decisions.

## 2026-12-27 — Central remediation batch 12

- Source/witness commit: 9309a7a34562667d845634fb8633809b5a01db2c. Host and Client compaction plan queue/history removals before transactional SQLite persistence. Peer ACK settlement and shared acknowledged-event persistence stage event and queue updates, commit pending-row effects together, and publish only after commit. Safe-floor settlement uses exact eligible local event IDs.
- Two M03 keys accepted NOT_RUN: AUX-065.failure_atomicity, AUX-066.failure_atomicity. Three authored tests cover Host late history fault, Client stale queue fault, and peer ACK late queue fault with retries. Peer cursor persistence, non-SQLite, distributed/cross-path concurrency and automatic controller routes are not certified. AUX-011/AUX-024 remain open pending controller-route witnesses.
- Canonical: 3058/3428 accepted (89.2065%); 370 open (221 PARTIAL, 120 MISSING, 29 BLOCKED). M01=85, M02=119, M03=166. 44 open rows provisionally classified implementation defects. All execution NOT_RUN. No tests, analyzer, build, app, Actions, main merge or worker resumption.
- See CENTRAL_ACCEPTANCE_BATCH_12_2026-12-27.json and R8_REMEDIATION_ROUTING_2026-12-27.csv. Continue central remediation before assigning new architects.

## 2026-12-27 — Central remediation batch 13

- Source/witness commit: a402db4b12a4a3bfd632cd42f8a967240b825c52. Windows update downloads stage installer bytes in an attempt-owned temporary directory only after HTTP success, enforce nonempty/advertised length and hash, rename validated bytes and register only after validation. Failed attempts are cleaned up; cleanup errors are surfaced. Previously downloaded file is not truncated by a failed new attempt.
- One M03 key accepted NOT_RUN: AUX-034.failure_atomicity. Authored Windows-only service test injects HTTP 503, hash rejection, later SQLite metadata fault, and retries with a valid artifact; no installer launch. Actual installation, filesystem crash recovery, cross-path concurrency, UI end-to-end and cleanup failure are not certified.
- Canonical: 3059/3428 accepted (89.2357%); 369 open (220 PARTIAL, 120 MISSING, 29 BLOCKED). M01=85, M02=119, M03=165. 43 open rows provisionally classified implementation defects. All execution NOT_RUN. No tests, analyzer, build, app, Actions, main merge or worker resumption.
- See CENTRAL_ACCEPTANCE_BATCH_13_2026-12-27.json and R9_REMEDIATION_ROUTING_2026-12-27.csv. Continue central remediation before assigning new architects.
