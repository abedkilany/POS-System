# R12 central review — consolidated A01–A06 (2026-12-28)

## Status and gate

**OPEN / NOT_RUN; central review and corrective routing, not final semantic certification.** All 200 R12 tasks and all 362 unique mandatory open axes from immutable plan `b5c50cf11066e93183f8785e5acc64b9dfb48516` are accounted for in [R12_CENTRAL_REVIEW.csv](R12_CENTRAL_REVIEW.csv). Plan baseline 3,066/3,428 accepted (89.44%); 362 open. The separate historical cells are not counted a second time. This review does not modify canonical ledger, source, or tests. No tests, Analyzer, Build, app, Actions, PR, or main integration. Existing A01 review source corrections remain pinned on its independent branch. No new acceptance from an architect's local “accepted”, source text, or NOT_RUN test.

Scope: fetched actual changed reports, source and test files at pinned branch heads, checked the presence/scope of candidate selectors, mapped per-axis dispositions and reviewed specific defects and cross-owner boundaries. Remaining focused candidates require exact semantic/compile review and selective integration before any promotion. Candidate locators in the CSV are possible relevant test-file/line references (including tests with multiple selectors), not independently certified evidence; historical locators remain prior witnesses, not current proof. No claim of compiling or independently re-reviewing each assertion in all 76 changed test files.

## Immutable delivery heads

| Delivery | Pinned head | Compare commits | Changed paths |
|---|---|---:|---:|
| a01 | [ef59a6d6be9c2f7c27f174258f70e10c0d0adbad](https://github.com/abedkilany/POS-System/commit/ef59a6d6be9c2f7c27f174258f70e10c0d0adbad) | 32 | 13 |
| central-a01-review | [983d22d5ac90bc3a0efe24c735659f69a0702632](https://github.com/abedkilany/POS-System/commit/983d22d5ac90bc3a0efe24c735659f69a0702632) | 33 | 15 |
| a02 | [29186cb03942705aae4a37cc66b3b5fe387dba98](https://github.com/abedkilany/POS-System/commit/29186cb03942705aae4a37cc66b3b5fe387dba98) | 38 | 30 |
| a03 | [c2e01c3888f2f828372bbf16823e49206971a3d2](https://github.com/abedkilany/POS-System/commit/c2e01c3888f2f828372bbf16823e49206971a3d2) | 31 | 21 |
| a04 | [5bdee4e9a01a629db35c2b8ac44d5afa77254273](https://github.com/abedkilany/POS-System/commit/5bdee4e9a01a629db35c2b8ac44d5afa77254273) | 18 | 6 |
| a05 | [c0943b6a6a8bc5080ccdecf8d5e959a0ea51b755](https://github.com/abedkilany/POS-System/commit/c0943b6a6a8bc5080ccdecf8d5e959a0ea51b755) | 35 | 23 |
| a06 | [ffbbc67526e7a573e4676c890bdf548bbbd88c9c](https://github.com/abedkilany/POS-System/commit/ffbbc67526e7a573e4676c890bdf548bbbd88c9c) | 15 | 1 |
| a06-w1 | [6b29ffa7f6ac95c8f5331789a3d90fb3298a5dfe](https://github.com/abedkilany/POS-System/commit/6b29ffa7f6ac95c8f5331789a3d90fb3298a5dfe) | 11 | 12 |
| a06-w2 | [eefb6d0e53dfaac6087b15c6f3a5e02069f52282](https://github.com/abedkilany/POS-System/commit/eefb6d0e53dfaac6087b15c6f3a5e02069f52282) | 5 | 5 |
| a06-w3 | [1c7eb5490acf616825781c190cf5931aade9cf5e](https://github.com/abedkilany/POS-System/commit/1c7eb5490acf616825781c190cf5931aade9cf5e) | 13 | 13 |

A06 architect branch is report-only: its authors' three separate worker heads are mandatory integration inputs. A02-W2 report is at repository root `A02_W2_PROGRESS.md`. Across the chosen source heads (A01 central review rather than its original duplicate, A02–A05 and A06 worker heads), 37 changed lib paths and 76 changed test paths were accessed, with no duplicate modified lib path across heads. This is path-level only, **not** proof of semantic compatibility or conflict-free cherry-picks. Compare commit counts are not an additive count of independent deliverables.

## Central disposition (requirement axes, not task counts)

| Disposition | A01 | A02 | A03 | A04 | A05 | A06 | Total |
|---|---:|---:|---:|---:|---:|---:|---:|
| READY_FOR_SELECTIVE_INTEGRATION | 5 | 0 | 0 | 0 | 0 | 0 | 5 |
| CORRECTION_REQUIRED | 15 | 28 | 22 | 23 | 16 | 8 | 112 |
| CROSS_TEAM_IMPLEMENTATION | 10 | 4 | 16 | 28 | 7 | 22 | 87 |
| IMPLEMENTATION_REQUIRED | 9 | 0 | 0 | 0 | 0 | 0 | 9 |
| ROUTE_RECONCILIATION_REQUIRED | 0 | 1 | 0 | 18 | 11 | 0 | 30 |
| FOCUSED_CANDIDATE_REVIEW | 0 | 14 | 24 | 2 | 17 | 20 | 77 |
| EXTERNAL_BOUNDARY_OPEN | 0 | 0 | 17 | 0 | 0 | 1 | 18 |
| SOURCE_ONLY_NEEDS_WITNESS | 0 | 0 | 0 | 7 | 10 | 7 | 24 |
| Total | 39 | 47 | 79 | 78 | 61 | 58 | 362 |

READY_FOR_SELECTIVE_INTEGRATION: only the five A01 reviewed axes, not ledger acceptance. FOCUSED_CANDIDATE_REVIEW: scope-relevant candidate exists; semantic review/integration remains. CORRECTION_REQUIRED / IMPLEMENTATION_REQUIRED: fix implementation, evidence or exact route gaps. CROSS_TEAM_IMPLEMENTATION: single writer plus explicit interface coordination. ROUTE_RECONCILIATION_REQUIRED: reconcile active indexed route, no new fake UX or blanket N/A. SOURCE_ONLY_NEEDS_WITNESS: actual behavioral proof needed. EXTERNAL_BOUNDARY_OPEN: controlled service/receiver/remote durability contract, not claims about live external systems.
Report locator missing for 24 requirement rows (18 tasks); 10 of those also have no exact changed candidate test locator. These are flagged for recovery, not silently deemed complete. See CSV.

## A01 included in full

[Original central A01 review report](R12_A01_CENTRAL_REVIEW.md) and [39 exact A01 dispositions](R12_A01_CENTRAL_REVIEW.csv) are copied unchanged into this branch. All 39 are included in the unified register. Independent corrected test files are at A01 review head `983d22d5ac90bc3a0efe24c735659f69a0702632`, not on this documentation-only branch.
A01 report claimed 18/1/14 tasks, actual row reconciliation was 17/1/15; 5 axes ready for selective integration (ACC-002, ACC-012/013 failure atomicity, CSH-001 and EXP-009 reversal). No whole-branch merge. ACC-008 real UI does not pass the explicit code used by test; ACC-010 field-equality dedup conflates distinct creates; expense catalog source-string tests are not behavior.

## Decisions already authorized — do not ask owner again

- D01/D02 same intent stable request identity, distinct intended request distinct identity; make receipt and mutation atomic; reject conflicting payload reuse. In-flight tap guard alone is insufficient.
- D04 retain unposted sales draft per approved scope; SAL-015 historical test checks empty cart instead and is not acceptance.
- D05 reversed date rejection with no write and normal ordered range. D06 selected restore; do not invent a merge UI. D07 stable command identity/receipt. D08 least privilege on actual app route. D09 verified backup/forward recovery, no plaintext secrets; receiver/readback only within authorized scope. D03 known platform dispatch and explicit later reprint, no physical exactly-once claim.
- Canonical DECISIONS.md owner addendum policies 01/05/06 resolve OD-007/OD-021, including nine ACC authorized same-company sync axes; preserve original posted history and use attributable compensation or supported forward recovery. Do not resurrect retired Direct or broaden tenant scope.
- Exact unsupported remote compensation behaviors/irreversible product choices still require evidence and, only where policy truly does not settle them, a precise decision request. Do not treat all remote behaviors as auto-authorized.

## High-priority independently identified issues and coordination

1. **A02 PUR-012:** actual `lib/data/app_store_warehouse_cash_transfers_refunds.dart` `refundPurchaseReturnCash` reads only amount for a prior key and returns before cache refresh. A reused key with a different requested amount/notes is not rejected and committed refund + failed refresh replay bypasses refresh. Existing tests verify one ledger/journal and spent entitlement; preserve transaction recheck but add request fingerprint and reconciliation, mismatch and late-refresh witness. A02-W1/W3 must integrate together.
2. **A02 inventory/pricing/manufacturing:** register actual `app_store_pricing_costing.dart`, inventory movement/expiry and manufacturing dialog/authoritative writer paths identified in worker reports. PRD-017/020/021 witnesses characterize defects; never promote a test asserting cache/SQLite divergence. QUO-002 needs actual sale creation boundary. PUR-001/004 guards need persistent same-intent replay. SAL-015 restart correction above.
3. **A03 settings/security:** consolidated profile failure tests are candidate pool, not all axes. SET-005 branding versus currency boundary mismatch. Remote logout/reset/registration: local atomicity does not prove remote success/local failure recovery. SEC-014 requires active peer/ACK seam coordinated with A04; D08 already approved. AUX-061/080 startup/credential migration with A05.
4. **A04 sync:** one focused changed snapshot pairing test; source-only permission/queue guards need behavioral witnesses. Local serialized ACK/queue or payload does not prove receiver. For SYS-044 / SYS-022 use stable command receipt; reconcile retired Direct cases against actual active LAN/unified path. Coordinate accounting sync, identity outbox, selected restore, and supplier pricing. Do not reimplement previously accepted AUX-069/AUX-078 axes.
5. **A05 backup/startup:** static startup/shutdown checks cannot prove actual lifecycle; inspect file-backed backup and mocked provider witnesses separately. Use D09 to retain last verified recovery copy, reconcile provider outcome, no secrets in plaintext; disconnect failure must preserve recoverable credentials. Selected-restore witness only proves unselected identity preservation. AUX-029 outbox is A04; AUX-004 cleanup must reconcile existing central repair and A03 ownership. AUX-004 failure/restart and SYS-008 failure need exact handover recovery.
6. **A06 outputs:** W1/W2/W3 source absent from architect branch. Distinguish controlled update handoff from installed-version rollback; diagnostics history preservation from reversal. BAR-002 scanner not label-print route; A02-W2 owns actual label flow. PDF dispatch/headers are not numeric oracle; SAL-019 has English/Helvetica numeric witness candidate, but embedded-font reports require independent output assertions. D05 RPT-017 trace actual picker with A01. D03 only coalesces known dispatch; later intentional print allowed.

## Execution order — resolve once, not six duplicate investigations

1. Preserve every head; integrate five reviewed A01 axes selectively on a separate integration branch only after hunk/dependency review; no wholesale app file merge.
2. Central file ownership addendum first: one authority per file, actual indexed live source, review existing fixes (including central AUX-004). Link every changed file back to its task and shared interface. Corrective packages: A01 accounting/expense and A03 shared identity; A02 stock/pricing/commerce with A06 print; A04 transport/command/outbox with A03/A05; A05 startup/restore/backup with A06 update; A06 artifact/report verification with actual business owners.
3. Split candidate review from implementation; 77 candidate axes are not blanket assigned to new implementation. Prioritize demonstrable source defects and policy-resolved blockers; submit exact witnesses with positive, negative, late failure and replay checks appropriate to each axis. Escalate only still-unresolved exact decision.
4. After integration, verify exact source SHA and selector against integrated head, path+semantic match and no contradictions; central ledger changes only after explicit central acceptance semantics are met. All execution remains NOT_RUN until owner authorizes validation phase. No PR/main/Actions.

## Resume

Use [R12_CENTRAL_REVIEW.csv](R12_CENTRAL_REVIEW.csv) as the unified work queue and preserve original exact R12 task and requirement IDs. This is a central review register, not a replacement for the canonical ledger. Next: targeted semantic review of 77 candidate axes and selective integration of five A01 axes; assign correction packages to owners after central ownership update. All 362 remain open until individually accepted; no duplicate count of historical cells.
