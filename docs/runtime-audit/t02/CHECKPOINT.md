# T02 — technical review wave 08 (2027-01-01)

Parent: `8a26c883b90386e48e7a5b26fb81b73a3444ee6e` (Wave 07). Continue from the central branch head.

- Direct authenticated ordinary ACK now requires an exact scoped receipt for a fully issued pull. Reject fabricated pull floors above Host/known peer progress, preserve the core snapshot-required response, and do not treat a push sequence claim as acknowledgement. Bind each pushed change envelope and explicit V2 source to the authenticated peer; reject explicitly mismatched scope before dispatch/apply.
- Scope checks around asynchronous steps and client confirmation added. Authored isolated test with false ACK/floor, spoofed origin, unchanged durable state, and positive matching snapshot/push/pull/ACK. Existing unbound endpoint behavior retained; current authenticated incremental client need not echo pullId. Historical peer state used for compatibility is not retroactively verified.
- Remaining: actual Windows execution, complete multi-chunk and parallel-request witnesses, atomic scope fencing through underlying persistence/maintenance (boundary checks alone do not undo already committed effects), legacy older authenticated snapshot ACK negotiation and other authorization/sync paths. An issued pull receipt is not proof that a remote device durably applied the batch.

SYS-005.sync remains REVIEWED_SCOPE_PENDING_NOT_RUN, not closed. Register unchanged: 18 reviewed (9 fix-authored, 2 scope-pending, 4 witness-strengthened, 3 witness-import-fixed), 3407 PENDING, 1 BLOCKED_WINDOWS, 2 owner N/A. All 3428 NOT_RUN. No Main or workflow changes. Next: complete Direct remaining scope/legacy/concurrency witnesses; high-risk accounting/inventory/archive/security review.

---

# T02 — technical review wave 07 (2027-01-01)

Parent: `c172db902a5714efeca5cab7ee1620df65cd7532`. Resume from this wave's central branch head.

- SYS-036.cross_module: authored targeted refresh based on the guarded receipt's verified SQLite table write targets and changed scalar keys, not the selected admin key. Receipt review can refresh without repeating DML. Pending writes are not cleared; observed conflicts cause an explicit committed-but-refresh-failed diagnostic and receipt review. Existing targeted runtime loads now read before replacing lists and this path never falls back to a full-store reload.
- Added isolated mounted SQL writer-to-product/profile consumer witness: separate selected key, independent durable values, unaffected neighboring product/scalar, nonempty pending sync rows, and receipt replay. Kept the original reverse-direction witness and T01 ledger unchanged.
- This is a source-authored candidate: no compilation or execution, no comprehensive assurance of all projections, in-flight concurrency or triggers/cascades. Continue targeted edge-case review; no semantic/runtime PASS.

Register: 18 rows reviewed in waves 05–07 (9 fix-authored, 2 scope-pending, 4 witness-strengthened, 3 witness-import-fixed); 3407 PENDING, 1 BLOCKED_WINDOWS, 2 owner N/A. All 3428 NOT_RUN. The 18 total does not increase because an already reviewed defect was addressed. No Main or workflow changes.

Next: Direct ACK/origin/scope review, then remaining high-risk rows in the handover. Continue isolated Windows gate only with explicit owner authorization.

---

# Resume notice — 2027-01-01

The current formal resumption package is [HANDOVER.md](HANDOVER.md), based on executable/audit candidate `d92ab8d6ca36ba8eeebfcf58c8c9730e915d13ec` (Wave 06). Read it before continuing; no semantic PASS or runtime execution is asserted. The save-only commit changes documentation only.

---

# T02 — technical review wave 06

Parent: `b5cd9d76f7f7c006b7d33c913f0af6cf0ed0ae71`. Seven additional requirement rows reviewed in selected historical variants. Source/test review only; NOT_RUN.

- Cash withdrawal tests: fixed ineffective orphan-journal oracle; snapshot all six posting tables, assert actual trigger failure and exact successful retry. Strengthened concurrency with one linked ledger/journal and exact amounts; strengthened reversal with exact original movement ID, inverse journal lines and no second reversal. Production cash withdrawal/reversal paths inspected; broader idempotency scope and permission paths not certified.
- Expiry-adjustment reversal: require injected journal-failure diagnostic, not arbitrary exception, while preserving original stock/batch/movement/journal/sync checks and positive retry.
- Transfer history and draft restart witnesses: added missing direct import of WarehouseTransferPage; importing inventory_page.dart does not export the different library. The owning page gate and recorded positive/negative history assertions were checked; no compilation or runtime pass inferred.

## Cumulative register

18 specific requirement rows reviewed in waves 05–06: 8 fix-authored, 2 scope-pending, 1 defect-open, 4 strengthened witnesses and 3 witness-import-fixed. 3407 remain PENDING; 1 BLOCKED_WINDOWS and 2 owner N/A. No full semantic or runtime PASS. T01 remains unchanged (3425/3426 static-accepted). The 78 historical variants' routes remain; reviewing a subset does not certify all variants. All execution NOT_RUN. No application source, workflow or Main changes in this wave. Tests were edited but not executed; no Analyzer, Build, application or Actions execution.

Detailed evidence: WAVE06_TECHNICAL_REVIEW.csv. Continue with unresolved SQL-to-consumer refresh, Direct ACK and origin binding, and remaining high-risk inventory/accounting/backup/security content.

---

# T02 — independent technical review wave 05

Parent: `7e0c06d1aa7a32d415bfac1c3b48e936d6908e70`. Source review only; NOT_RUN, not full T02 acceptance. T01 numbers and locator routes unchanged.

## Findings and delivery

- SQL editor previously committed the DML and verified preimage receipt before independently appending the mounted editor's audit event. A failed event could leave changed business data without audit history. The guarded production path now places DML, intent receipt and audit-chain append in the same SQLite transaction, captures actor metadata before execution, checks authorization again before commit, and never appends a second event on replay. Legacy receipts remain unchanged and a missing linked event is explicitly reported; no historical audit events are invented. Legacy unguarded service calls are not audited by this new guarded contract.
- Witnesses assert actual table rows, untouched data, preimages, receipt/event cardinality and actor/operation linkage, including a real abort trigger on audit_logs, permission loss, concurrent same-intent calls, correction and reopen. Fixed missing dart:convert import in the mounted database witness. This is authored evidence, not a successful run.
- Direct Host endpoint previously applied the authenticated peer binding only to snapshot-related requests; a generic push/ACK could identify a different peer and update its state. All six authenticated dispatch routes now reject mismatched device or current Host store/branch/epoch before handler dispatch. Negative tests assert peer states unchanged and retain positive pull and exact matching snapshot ACK. This does not certify generic same-peer ACK claims, change-origin binding, scope races during asynchronous dispatch, or legacy unauthenticated paths.
- OPEN: SQL cross-module witness proves app-to-SQL only. SQL write may touch unrelated tables while mounted refresh keys off the selected table/domain; scalar-cache reads can stay stale. Do not clear pending writes as a cache-refresh workaround. Need a safe affected-table refresh strategy and positive mounted SQL-to-consumer witness. No unsupported fix or closure claimed.

## Review register

- 11 applicable requirement rows examined in this limited review: 8 fix-authored, 2 scope-review-pending, 1 defect-open.
- 3414 applicable rows remain PENDING for semantic review and 1 is BLOCKED_WINDOWS; 2 previously approved N/A unchanged. None of the 11 is a runtime PASS or full semantic certification.
- Detailed source/witness references and limitations: WAVE05_TECHNICAL_REVIEW.csv. All 3426 applicable routes remain present; T01 remains 3425/3426 static-accepted, AUX-034.reversal PARTIAL pending isolated Windows rollback. No Main or workflow changes; no Tests, Analyzer, Build, application or Actions executed.

## Next

Resolve safe SQL-to-consumer refresh and complete Direct ACK/origin authorization review; continue high-risk accounting, inventory, archive-security and rollback semantic review. Do not declare T02 closed until actual assertion/fixture and application paths have been reviewed across every applicable case. T03 runtime execution is separately gated by owner instructions.

---

# T02 — independent review wave 04

Parent: `b76626de4c9e4a8fba53fb04711a6d48a3bbbe0f` (wave 03). Source-integration gate for the 78 historical variant cases is complete. Full T02 semantic review and runtime acceptance are NOT complete.

## Actual delivery

- Recovered all 78 requirement routes as 66 targeted test registrations, from 41 historical witness files. 40 dedicated discoverable test files (39 Dart, one Node) contain only the specifically routed tests, with their original callback bodies, setup/teardown, imports, and support definitions preserved. Removed 340 unrelated historical test registrations from the derived files rather than duplicating older suites. All 66 target bodies have assertion calls (static count, not proof of valid assertions).
- AUX-063.calculation merged additively into the existing canonical phase-4 idempotency test: retained all prior callback tokens in order, seeded an exact 7-unit movement at unit cost 3.25 and asserted the resulting active batch cost equals 3.25. All other canonical test registrations unchanged.
- Compared the exact retained registration/title and callback tokens before/after extraction. All intended titles occur exactly once in their targeted file. Direct local/application import paths resolve against the candidate tree; the shared Phase5 fixture's four referenced prefixed symbols exist. This is lexical/static checking, not Dart/Node analysis or compilation; old API compatibility and unused helpers/imports still require review. No success inferred from titles alone.
- The Node SEC-012 variant preserves the first same-intent concurrent request race, exact receipt replay and revocation checks; it requires explicitly isolated disposable Postgres via R18_TEST_DATABASE_URL and its child import is resolved from repo root. Do not run against a business database.
- Retired the 41 non-discoverable duplicate witness files from this candidate tree after deriving the targeted tests. Every unmodified historical blob remains recoverable using the wave-03 parent commit, its original recorded revision, and exact blob SHA. No canonical evidence removed. Please use the new routing CSV for these 78 requirements (it supersedes wave-03 routing for those IDs).
- No application source, T01 ledger, Main, or Actions changes. No Tests, Analyzer, Build, app, Node test or Actions execution.

## Register after wave 04

- TARGETED_HISTORICAL_TEST_PENDING_SEMANTIC: 77
- PRESENT_PENDING_SEMANTIC: 1678
- RESTORED_PENDING_SEMANTIC: 1663
- REANCHORED_PENDING_SEMANTIC: 2
- RESTORED_CANONICAL_PENDING_SEMANTIC: 4
- NEW_WITNESS_PENDING_SEMANTIC: 1
- OWNER_NA: 2
- CANONICAL_ADDITIVE_ASSERTIONS_PENDING_SEMANTIC: 1

3426 applicable requirements have source-level test routes; zero historical-variant integration gaps remain. The two owner-approved N/A and one mandatory T01 PARTIAL Windows rollback gate remain unchanged. All runtime results remain NOT_RUN. No semantic PASS is declared.

## Next

T02 independent semantic review of current production paths, actual assertions/expected values, fixture/API compatibility, isolation and defects (including SQL audit atomicity, Direct matching ACK, archive security, Windows rollback). In particular, do not assume that restored historical tests compile or pass. T03 Windows execution requires owner approval.

---

# T02 — independent review wave 03

Parent: `35478fdc476cd24596be661a938269fd88b5af17` (wave 02). This reconciles routing for the 85 recorded selector differences, not full semantic acceptance. T01 remains 3425/3426 static-accepted; AUX-034.reversal is PARTIAL, two owner-approved N/A.

## Actual changes

- Compared 111 current/historical path-revision combinations for all 85 selector differences across 39 canonical paths.
- Four historical supersets restore one missing test each directly to the canonical test files (PUR-011.invalid_boundary, EXP-004.retry_idempotency, RPT-012.calculation, AUX-049.restart). For each, all current test registrations' titles and tokenized callbacks match, non-test support tokens match, and no previously matched ledger selector is lost. This is a static comparison, not a compiler or runtime result.
- Two renamed witnesses re-anchored to a current title because their historical and current callback tokens match: SET-015.cross_module and SAL-011.reversal. No test renamed. Helper behavior still needs semantic review.
- SYS-042.invalid_boundary was genuinely misanchored: the recorded source only tested missing permissions, not blank folder ID. A new mounted Settings witness checks an authorized connected Drive panel with a blank folder ID, positive panel controls, no folder-link affordance, no clipboard write, and unchanged credentials/folder. It is authored and unexecuted.
- 78 requirements have their exact historical source preserved in 41 distinct unmodified witness blobs. Forty Dart variants are adjacent to their canonical paths but end in _witness.dart, not _test.dart, to avoid default Flutter discovery; the server variant is stored as .mjs.txt so Node will not auto-discover it. These are NOT integrated into the canonical suite, still require source/fixture reconciliation and explicit safe execution planning. For INV-017.concurrency and AUX-063.calculation the recorded selector is a comment marker, and the actual test title is separately recorded. Do not rename tests merely to match the ledger.
- The Postgres variant requires an explicitly isolated disposable database and runs its child import from repository root; no runtime authorization is implied. No app source changed; no tests, Analyzer, Build, app, Actions or Main merge.

## Register after wave 03

- HISTORICAL_VARIANT_PENDING_INTEGRATION: 78
- PRESENT_PENDING_SEMANTIC: 1678
- RESTORED_PENDING_SEMANTIC: 1663
- REANCHORED_PENDING_SEMANTIC: 2
- RESTORED_CANONICAL_PENDING_SEMANTIC: 4
- NEW_WITNESS_PENDING_SEMANTIC: 1
- OWNER_NA: 2

3348 applicable requirements now route to canonical selectors or new/reanchored canonical witnesses; 78 remain historical variants pending integration. All 3426 applicable requirements have an explicit evidence route, but **no T02 semantic acceptance is claimed**. Original T01 ledger is preserved. The 85-row routing CSV specifies exact current or historical titles and provenance.

## Next

Integrate/review the 78 noncanonical witnesses without losing newer tests, then complete the independent source/test/assertion review and open defects. No execution until explicitly authorized.

---

# T02 — independent review wave 02

Parent: `dd3e915a9250be949a50c67b69f7ab28e99749e3` (wave 01). T01 remains 3425/3426 static-accepted, 1 partial Windows rollback and 2 owner-approved exclusions. No execution or Main merge.

## Full locator reconciliation

- Used the exact parent Git tree (2002 entries, not truncated) and all 3426 applicable ledger rows. At the start of wave 02, 1766 rows had their witness path present and 1660 referred to 633 absent paths.
- Acquired 633 original test blobs from verified manager snapshots or exact historical ledger commits. Selected the strongest literal-selector match where multiple source revisions were examined, without editing the test bodies or overwriting existing files. All direct statically detected relative Dart imports and `package:ventio/` application imports resolve to paths in the parent tree or this restoration set; this does not establish API compatibility or test correctness.
- Checked all 963 distinct applicable witness paths and their recorded literal selector strings, including 330 previously present files. For differing variants, checked 113 additional historical path/revision combinations. The result is 3341 matched locator rows and 85 selector differences, not semantic acceptance. All 3426 applicable witness paths now exist in the candidate tree.
- Review register covers 3428 ledger rows exactly once. Execution remains NOT_RUN. T01 history and acceptance numbers are unchanged.
- Original Git blobs restored directly: 633. No application source changed. No Tests, Analyzer, Build, app, Actions, Main merge.

## Current locator register

- SELECTOR_MISMATCH: 85
- PRESENT_PENDING_SEMANTIC: 1678
- RESTORED_PENDING_SEMANTIC: 1663
- OWNER_NA: 2

## Next gate

Reconcile each of the 85 exact-selector differences against the historical source and current implementation; never rename tests merely to satisfy a string. The inventory records the chosen source revision and Git blob for all 963 paths. Then independently review actual test bodies, assertions, fixtures, imports/APIs, and safety/isolation. Prior T02 defect findings remain open; specifically SQL audit atomicity, Direct compatibility, archive security and actual isolated Windows rollback. No runtime PASS and no release approval. Do not run any execution until the owner explicitly authorizes it.

---

# T02 — independent review wave 01

Base: `5919f1f6285698c124f2680a75e877df9f15de17` (T01 Batch 43), unchanged. T01 recorded 3425/3426 applicable static accepted, 1 PARTIAL, 2 owner-approved N/A. T02 is separate; all execution remains NOT_RUN. No Main merge.

## Actual delivery

- Checked 36 distinct witness paths for 64 high-risk ledger rows at the exact base (Direct recovery, SQL editor, Windows installer, phase-4 cutover, foundation/cost/accounting). 15 paths returned 404 (20 sampled rows); 21 were present (42 sampled selector strings found, 2 absent). This is a locator audit, not semantic certification.
- Recovered 15 historical files from their recorded witness commits; these cover 24 ledger rows including four collateral cases. The installer download witness uses the stronger historical AUX-002 version (exact bytes and rediscovery) with a combined selector containing both prior names. All 17 distinct application import paths and the shared M03 fixture exist at the base. Original T01 anchors are preserved as historical provenance; no blanket acceptance or count inflation.
- Run no tests, Analyzer, Build, app or Actions. Imported files still need API/fixture compatibility, expected-value and semantic review before execution.
- Register contains all 3428 unique ledger keys, with the two owner-approved N/A preserved.

## Locator totals after restoration

- PENDING_LOCATOR: 3358
- PRESENT_PENDING_SEMANTIC: 42
- RESTORED_PENDING_SEMANTIC: 24
- OWNER_NA: 2
- SELECTOR_MISMATCH: 2

## High-priority independent findings (not closed)

1. T02-F01: Historical evidence was distributed across worker commits; a high T01 static ratio did not guarantee that its tests were present on the central candidate. The 15 restored files are a first integration batch only. Continue reconciling every applicable witness path and selector with the historical exact revision. Do not delete evidence or copy worker production code indiscriminately. Validate imported tests against the current APIs, fixture isolation and intended behavior, then re-anchor with exact new selectors.
2. T02-F02: AUX-063.calculation and AUX-073.restart have existing central files whose recorded selector strings were not found. Inspect exact historical revision, compare the methods and expected values, then reconcile without overwriting newer central tests.
3. T02-F03: SYS-036.normal / failure_atomicity / retry_idempotency. The mounted editor calls the SQL transaction and only after it returns calls the audit logger in a separate await. A crash or audit failure between the durable write and audit record can leave an already-committed edit without its normal audit event; receipt replay deliberately skips the audit. Review atomic audit integration or a durable outbox and author fault/reopen/retry witnesses. Existing intent test covers data and preimages, not the mounted audit event across that failure window. No production fix claimed yet.
4. T02-F04: SYS-005.sync: source enforces matching scoped job, sequence and cursor for snapshot ACK; the witness uses real independent SQLite stores and controlled wire, not a two-device production run. Review legacy peer compatibility and general ACK path separately before certification. No bypass or regression asserted without full adapter review.
5. T02-F05: AUX-063/073/074.reversal: recovery uses hashed online backup and restores to a distinct file. It does not establish historic data absent before capture. Review raw archives' Windows ACLs, retention/storage exhaustion, and external writer exclusion; the process lock is advisory. Authored witnesses check a subset of mutations and archived rows; also validate current-state expected values and noninterference.
6. AUX-034.reversal remains PARTIAL and blocked on the actual authorized isolated installed-version Windows rollback with trusted publisher/manifest and safe data handling. A prepared kit is not execution.

## Next

First reconcile remaining locator rows in batches, with an explicit record for historical-only evidence and updated selectors. Review source/test/expected values independently; maintain a defect queue and repair candidate sources only after confirming each defect. T03 only with explicit permission on isolated Windows; retain NOT_RUN. No change to T01 register or main.
