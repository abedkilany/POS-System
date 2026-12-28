# R12 central independent review — A01 (2026-12-28)
 
Input A01 `ef59a6d6be9c2f7c27f174258f70e10c0d0adbad`, plan `b5c50cf11066e93183f8785e5acc64b9dfb48516`. A01 branch preserved unchanged. This review branch is based on the A01 delivery to pin the corrected witness context; **do not merge it wholesale**. No canonical ledger change, tests, Analyzer, Build, app, Actions, PR or main merge. Results are static review only; all execution NOT_RUN.

## Reconcile report versus actual rows
A01 published 32 commits affecting 13 files. Row-by-row re-count: 17 tasks accepted locally (19 requirement axes), 1 partial (1 axis), 15 blocked (19 axes). The reported 18/1/14 is incorrect: W1 actually 5/1/7; W2 2/0/8; W3 10/0/0. All 33 task IDs and 39 axes reconcile with R12_TASKS.csv. Central disposition below is not the A01 local acceptance count.

| Central disposition | Requirement axes |
|---|---:|
| READY_FOR_SELECTIVE_INTEGRATION | 5 |
| CORRECTION_REQUIRED | 15 |
| CROSS_TEAM_IMPLEMENTATION | 10 |
| IMPLEMENTATION_REQUIRED | 9 |
| Total | 39 |

[Exact requirement-level routing](R12_A01_CENTRAL_REVIEW.csv). "Ready" means source/witness candidate reviewed statically within stated scope, pending integration and pinning to the central source revision; NOT_RUN, not a status promotion. Never merge all three modified app files as a unit. Recheck actual dependency and conflicting changes after all teams deliver.

## Positive review and focused witness repairs
- ACC-002.retry_idempotency: indexed ledger edit calls updateAccount; normalized equality early return prevents second version/audit on sequential retry. Explicit drift import added to `test/runtime_audit_accounting_chart_test.dart` (selector: replaying an unchanged ledger account edit does not write a second version or audit entry). Concurrent stale reads are outside scope.
- ACC-012.failure_atomicity and ACC-013.failure_atomicity: indexed confirmed UI invokes settleCheque/bounceCheque; mutation and audit insert in single transaction. `test/runtime_audit_r12_a1_w1_acc012_failure_test.dart` and `...acc013_failure_test.dart` now compare entire durable cheque row after injected audit failure and prove successful retry after removing the trigger, with exactly one audit and correct status/notes. Removed redundant direct db.close before migration manager reset in these two files. No remote effect claimed.
- CSH-001.reversal: `test/runtime_audit_r12_a1_w2_csh001_reversal_test.dart` proves funded shift opening compensated by exact equal-count closing deposit. Scope funded compensation only, not reversal of arbitrary closed session. Source verifies shift_open_funding and shift_close_transfer linked transfers and retained audit.
- EXP-009.reversal: `test/runtime_audit_r12_a1_w2_exp009_reversal_test.dart` verifies monetary compensation at actual service boundary with linked opposite ledger, journal lines and preserved history; source confirms cash refund UI delegates through AppStore to voucher service and reversal service links original. Not an independent UI undo guarantee.

## Corrections — preserve useful source changes; do not promote inadequate evidence
- ACC-008: actual `accounting_page_advanced_cash.dart#_createCashLocationDialog` does not pass code, whereas authored test passes fixed code. Backend defaults to a time-derived code. The real route requires stable intent with distinct intentional creates. Same-code transaction/audit fix should be preserved selectively.
- ACC-010: permanent content-equality dedup includes mutable is_default. It can suppress intentional new operations or duplicate replay after default changes. Supply stable request ID or true documented unique business identity; verify repeated and distinct intents. Preserve transactional audit.
- ACC-016: VAT scalar replay only; tax profile selection still missing. Coordinate A03-W1.
- All 12 axes in expense catalog EXP-012–018: authored `test/runtime_audit_r12_a01_w3_exp012_atomicity_test.dart` only reads source text, uses substring assertions. These are SOURCE_CONTRACT_ONLY, **not behavioral evidence** under DECISIONS.md. The actual _saveCatalog uses atomic scalar helper in native SQLite, but non-SQLite fallback writes sequentially; don't claim fallback transactional. _catalogManagerOpen is instance-local, and _mergeLegacyExpensesIntoCatalog starts an unawaited save. Need real SQLite failure/rollback and visible-state witnesses, and actual overlapping/replay routes. Review selected item/archive branches and no extra write. No blanket acceptance from source strings.

## Correct stale policy references; stop reopening settled owner choices
- Canonical `docs/runtime-audit/DECISIONS.md`, "Owner authorization addendum — 2026-01-08", policies 01/05/06 explicitly supersede old OD-007/OD-021 options in OWNER_DECISIONS.md. OD-001–022 RESOLVED_POLICY. Nine ACC sync axes (011/012/013/015/017/018/019/021/022) are REQUIRED among authorized same-company devices. These are implementation gaps, not an owner policy conflict. A04 owns transport and shared outbox; A01 owns business mapping/fixtures. Do not add cross-company sync, resurrect retired Direct or expose secrets.
- Posted financial changes require safe attributable compensation or recovery, never erase original history. ACC-012/013/014/017/018 reversal and CSH-002 reversal remain gaps; exact implementation choice may still need escalation if unsafe, but no blanket new OD-007 policy approval is necessary.
- `OWNER_DECISIONS_D01_D09_2026-12-27.md` D05 explicitly APPROVES RPT-004 reversed-date rejection with clear validation/no writes, ordered range preserved. Implement exact path rather than asking again. Coordinate actual A06 shared report owner if needed.

## Ownership coordination (review routing addendum; no concurrent-file edits)
- A01-W2: assign previously unallocated `lib/data/app_store_catalog_parties_expenses_expense_posting.dart` for EXP-001 draft atomicity + replay. Source `addOrUpdateExpense` puts cache and records sync before _saveDirty. Stage typed durable row and outbox before publishing cache, preserve stable identity and audit. A04 owns shared outbox helper; request narrowly scoped changes if needed. This is a proposed exclusive registration for the next work round; confirm no other in-flight writer before editing.
- A01-W1: register previously unallocated `lib/features/accounting/accounting_page_advanced_cash.dart` for ACC-008 actual UI route; use same exclusive registration check.
- A02-W2: SUP-002 repeated supplier edit, owner of shared catalog/parties implementation. A01 supplies expected exact replay semantics; no duplicate writers.
- A03-W1: ACC-016 tax profile replay, using its profile/tax boundary.
- A04: nine accounting sync requirements; prioritize once current assigned work is secure. Align actual snapshot/delta, authorization, receiver proof and durable restart. A06/A01 coordinate RPT-004 route as necessary. Do not interrupt active workers or assign new parallel work to same source file.

All 34 not-ready axes have concrete next actions in CSV; no new blanket inventory. Plan 3066/3428 accepted and 362 open remains unchanged until independent selective integration. No claim of successful execution.
