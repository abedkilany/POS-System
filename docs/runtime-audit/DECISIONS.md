# T01a / T01b decisions and blockers

## Evidence rules

- The current checkout is pinned to the registry's baseline commit for source review. Registry entries and issue comments are indexes and provenance, not substitutes for the code at the pinned source lines.
- A static link or declaration is not a verified behavioral outcome. Existing case execution remains `NOT_RUN`.
- Do not resolve product policy by assumption. When code establishes reachable behavior but not the intended policy, record the exact function/cell, source evidence, competing outcomes, and owner dependency.
- N/A requires a source-backed explanation of why the axis does not apply to that bounded operation. Missing tests, missing evidence, or unavailable policy do not justify N/A.

## Current unresolved items

At the baseline reconciliation, 2,591 applicability cells were `PENDING` and all 331 literal-unknown cells were `OPEN`. Current inventory is 2,515 `PENDING` slots and 330 `OPEN` unknown cells; SEC-001.T has one source-backed partial resolution. Each must first be examined against its indexed function and actual source. Only source-insufficient policy questions should be escalated after independent code and test review is complete.

The registry's 600 legacy cases are all marked `PENDING` and `NOT_RUN`; 253 have no function link. Existing 51 `STATIC_LIMITED` and 3 `SUPPORTING_ONLY` mapping annotations are provisional, not reviewed decisions. No acceptance is inferred from current links.

## Source-insufficient negative evidence identified during SEC assessment

The original indexed SEC unknowns were SEC-001.T, SEC-001.R, and SEC-002.R / SEC-004.R through SEC-009.R (9 cells). SEC-001.T is now resolved as a partial transaction-boundary field; eight remain open. Existing Issue #15 source notes identify a bounded review of the security persistence/authentication owners and user/role UI; those notes describe add/update/delete sequences but no same-ID rollback/restore. The note explicitly retains all nine as `?` because bounded absence is not proof that no relevant inverse exists elsewhere: [7847801642](https://github.com/abedkilany/POS-System/issues/15#issuecomment-7847801642). This is useful evidence about the traced route and the limit of that search, not a per-cell closure. Do not change the cells without either a complete source trace that supports an exact field value or a policy decision that defines what evidence is sufficient to conclude no reversal path exists.

Owner-decision candidate, deferred: choose whether the T01 contract accepts bounded same-ID route searches as evidence of “no reversal” (and what search boundary is required), or requires a wider call-graph/lifecycle proof. Continue independent source review before escalating.

## SEC applicability decisions recorded in this batch

Set `cross_module` to `REQUIRED` for SEC-001 through SEC-010 except SEC-011, and SEC-012 through SEC-014 (13 slots). Direct code paths cross named UI/service/domain/persistence/sync/audit/control-plane boundaries; exact per-row citations and bounded reasons are in `obligations.json`. SEC-011 was already `REQUIRED` and was not changed. This is only an applicability decision: it does not assert successful runtime behavior, complete coverage, transaction atomicity, or policy correctness beyond the stated cross-boundary fact.

## SEC invalid-boundary applicability decisions recorded in this batch

Set `invalid_boundary` to REQUIRED for SEC-001, SEC-002, SEC-004, SEC-006, SEC-007, SEC-009, and SEC-013 because each accepts a username/password, role/user identifier, permission selection, or registration payload and the cited code validates it or guards an invalid/prohibited state. Set it to N/A for SEC-003 and SEC-014 because logout and resume-status are parameterless actions with no user-supplied payload; remote result/failure boundaries remain tracked by their own axes. Each row carries its own reason and source evidence in `obligations.json`. This is applicability only and does not claim the scenarios are covered or executed.

## SEC stateful-path applicability decisions recorded in this batch

For the SEC rows whose source paths persist shared state or cross remote/local steps, set `retry_idempotency` REQUIRED on SEC-002–010 and SEC-011–014 (13 slots), `concurrency` REQUIRED on the same 13 slots, and `failure_atomicity` REQUIRED on SEC-002–010 and SEC-012–014 (12 slots). Set `restart` REQUIRED on SEC-002, SEC-003, SEC-013, and SEC-014 (4 slots). Each row carries code links and a scope-limited rationale in `obligations.json`. These are applicability requirements to inspect; none asserts a safe retry, serialization, rollback, or restart result.

## SEC synchronization-axis decisions recorded in this batch

Set `sync` to REQUIRED for SEC-004 through SEC-009 because the exact user/role mutation service records sync changes and persists sync state. Set `sync` to N/A for SEC-001, SEC-002, SEC-003, SEC-010, SEC-012, and SEC-013 because the bounded functions are setup, auth/session, password-reset, or registration/control-plane paths that persist their own local/account state but do not dispatch application data synchronization. N/A is scoped to the application data-sync axis and does not hide their physical writes or remote control-plane dependencies. SEC-011 and SEC-014 were already REQUIRED and were not changed. Per-row evidence and exact reasons are in `obligations.json`.

## SET synchronization-axis decisions recorded in this batch

Set `sync` to REQUIRED for SET-001–SET-009, SET-012, SET-014–SET-017, SET-020, and SET-022 (16 slots): the source shows initial transport state, store-profile sync records, device-identity sync records, or accounting mutation hooks that record accounting changes for sync. Set it to N/A for SET-010, SET-011, SET-013, SET-018, SET-019, and SET-021 (6 slots): the bounded operation persists a local theme/locale/shortcut/barcode-feedback preference or emits a sound test, without dispatching application data sync. This N/A classification does not imply those paths are covered by tests. All rows have direct source evidence in `obligations.json`; retry, concurrency, failure, cross-module and reversal axes remain under review.

## SET cross-module applicability decisions recorded in this batch

Set `cross_module` to REQUIRED for all 22 SET functions. The operation-level source traces show each path crossing from a settings control into a shared runtime, profile, accounting, identity, shortcut, barcode-feedback, shell, sync, or platform-output service/consumer. This is a boundary-applicability disposition only: it does not claim every consumer path is covered or that business results reconcile. Per-ID reason and source links are in `obligations.json`.

## SET retry, concurrency, failure and restart decisions recorded in this batch

For SET-002–SET-009, SET-012, SET-014–SET-017, SET-020, and SET-022, set retry/idempotency, concurrency, and failure atomicity to REQUIRED because each path persists shared profile, identity, or cash-location state across storage/sync/accounting boundaries. SET-021 sound test has retry/idempotency N/A and failure atomicity N/A because it emits audio/haptic output without a persistent business/settings transaction; its concurrency axis is REQUIRED because the shared player path serializes forced playback through `_activePlayback`. Its restart axis is N/A because the action is one-shot output and writes no persistent state. Each status is backed by exact code links in `obligations.json`; no safe behavior is inferred.


## PRD literal-unknown review

All 25 PRD residual cells from the exact historical residual list in Issue #15 comment 7847801642 were rechecked individually and remain OPEN. Cell-level findings and paths are recorded in `obligations.json`; group notes are in `PRD_SOURCE_REVIEW.md`. The owner decision OD-004 records that bounded absence, incomplete transaction proof, and external print-output boundaries do not support an unqualified field value without an agreed evidence threshold.

## MFG source applicability decisions

MFG-001–015 were source-reviewed. Eighty previously pending applicability cells were dispositioned with direct implementation links and bounded rationales. BOM creation/edit cost-estimation and accounting reconciliation, order lifecycle cross-domain lookups and sync, and completion/edit/reversal stock and accounting paths were marked where present. Cost estimates, read/view/print routes and dialog-local component actions were separated from durable business writes. MFG-014/015 physical persistence and restart applicability were corrected to N/A for their dialog-local route. MFG-011.R and MFG-012.R are resolved N/A from read/output-only routes. Six draft lifecycle reversal cells and four corresponding historical unknowns remain open under OD-012. Source findings: `MFG_SOURCE_REVIEW.md`; cell evidence is in `obligations.json`.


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

## T01b accepted review rules and closure audit — 2026-01-08

- Function links were reviewed against the exact legacy declaration body and assertion evidence. 576 legacy declarations retain function links; 24 generic shell, helper, model, or visual checks are recorded as supporting-only with reasons.
- Source Contracts are counted only as source/architecture evidence, not behavioral coverage. Integration and behavioral assertions are separated in the row-level matrix. Two byte-identical duplicate pairs are reported without changing their tests.
- No legacy test is assigned an R-ID without a direct risk-specific assertion. The preserved AUD scenarios provide direct risk links for all 67 R-IDs; all 374 remain NOT_RUN.
- The resulting 4,596-slot matrix separates 1,268 planned-but-NOT_RUN cases from 2,160 gaps. Each gap is an actionable REQUIRED function/axis row in `T01C_GAPS.csv`.
- Independent static audit and the reusable `tool/validate_t01_closure.py` audit passed. This establishes registry review closure only, not runtime correctness or PASS.

## T01c implementation decision — scenario census and behavioral evidence

The T01c static validator now derives the authored scenario count from registry and review records and checks exact ID parity, so each completed batch can add scenarios without hard-coded census edits. A scenario contributes planned coverage only when it links an applicable REQUIRED matrix row with behavioral assertions; `SOURCE_CONTRACT_ONLY` cases remain excluded. All authored outcomes remain `NOT_RUN` until executed in a later authorized phase.

## T01c validator guard expansion — 2026-12-22

The read-only closure validator now checks duplicate function/risk/case IDs, duplicate coverage and gap keys, every case reference used by the matrix, unsupported `PLANNED_NOT_RUN` behavioral claims, and exact registry/review authored-ID parity. Source-contract-only cases remain prohibited from behavioral rows. This validates the corresponding static closure conditions; it does not establish runtime behavior or test execution.
