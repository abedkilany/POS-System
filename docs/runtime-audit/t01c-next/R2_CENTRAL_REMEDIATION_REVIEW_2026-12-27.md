# T01c — consolidated architect delivery review / execution routing (2026-12-27)

Canonical baseline: `cd777be4f72ff52064c5c1b230ab7a16f04b9c5a` on `audit/t01c/next/architect-delivery`.

**This is a planning/review overlay, not central acceptance or a runtime result.** The canonical ledger remains 3025/3428 ACCEPTED_NOT_RUN (88.24%), 403 open (240 PARTIAL, 120 MISSING, 43 BLOCKED). No app modification, test run, Analyzer, build, app launch, Actions, merge or worker restart. No owner decision is assumed approved.

## Verified deliveries

- M01: [pinned report](https://github.com/abedkilany/POS-System/blob/f782fb7ecf6946fe0774e0b043e427b63024892c/docs/runtime-audit/t01c-next/M01_ARCHITECT_DELIVERY.md) on `audit/t01c/next/arch-m01-r2`, tip `f782fb7ecf6946fe0774e0b043e427b63024892c`; descendant of baseline. One new test file with three selectors; one positive candidate and two authorization-regression expectations.
- M02: [pinned report](https://github.com/abedkilany/POS-System/blob/8b7594a2dc95be0fb0ccf0fa0e0132cd41f94b3f/docs/runtime-audit/t01c-next/worker-deliveries/M02-ARCHITECT-CHECKPOINT.md) on `audit/t01c/next/arch-m02-r2`, tip `8b7594a2dc95be0fb0ccf0fa0e0132cd41f94b3f`; descendant of baseline. Documentation changes only.
- M03: [pinned report](https://github.com/abedkilany/POS-System/blob/f0727601f1211618bbc68008e433bbfad1fb66e6/docs/runtime-audit/t01c-next/M03_EVIDENCE_REVIEW_2026-12-27.md) on `audit/t01c/next/arch-m03-r2`, tip `f0727601f1211618bbc68008e433bbfad1fb66e6`; descendant of baseline. Documentation changes only.

Compared each remote branch against baseline and checked remote tip. Read the full 403-row central gaps and triage, architect reports/worker lane reports, and new M01 test; checked selected Sales callbacks directly. This is not a fresh semantic certification of every source route or every archived witness. Counts below are proposed **work routing**, not verified defect counts or acceptance. Original categories preserved separately in the CSV; new routing incorporates report-backed findings and preserves uncertainty.

## Remediation routing — mutually exclusive primary action

| Owner | IMPLEMENTATION_DEFECT | FUNCTIONAL_DECISION | TEST_ONLY | EVIDENCE_REVIEW | SOURCE_TRACE | ENVIRONMENT | Total |
|---|---:|---:|---:|---:|---:|---:|---:|
| M01 | 19 | 8 | 2 | 16 | 55 | 0 | 100 |
| M02 | 31 | 49 | 4 | 19 | 20 | 3 | 126 |
| M03 | 41 | 19 | 15 | 34 | 62 | 6 | 177 |
| Total | 91 | 76 | 21 | 69 | 137 | 9 | 403 |

- IMPLEMENTATION_DEFECT: suspected or source-backed repair route, not 91 separate independently proven bugs. Confirm exact code and fix shared root cause once, with per-key regression proof. Eight retired-client rows require validating supported endpoints or retirement scope; do **not** blindly reactivate retired services. Preserve completed AUX-069/AUX-078 rows.
- FUNCTIONAL_DECISION: 76 keys mapped to nine decision groups below; some also need engineering/fixtures.
- TEST_ONLY: candidate for test writing/extension, contingent on source compatibility. Includes SAL-003.permissions, not yet accepted.
- EVIDENCE_REVIEW: 69 unresolved rows with an existing immutable locator; review semantics and repair provenance where needed. SOURCE_TRACE: 137 unresolved rows without a pinned witness; trace source, reuse archived work, write missing evidence; do not assume these are all simply tests or all defects.
- ENVIRONMENT: nine rows whose primary next action is a controlled seam/fixture or platform constraint; mock scope must be declared. No real sync/provider/OS claims from mock-only evidence.

## Provenance overlay (not additional requirements)

M03 reported 74 exact matches, 8 selector mismatches, 6 absent hashes, 8 unavailable paths, and 81 no pinned witnesses. Across all 403 rows, 235 have no pinned witness. M01/M02 pin checks are not certified here. Repair 22 M03 citation exceptions on the actual immutable revision; do not promote status on location/hash alone. For SYS-008.failure_atomicity the M03 report identifies a candidate at 95d9ac5becad3c6efd089939fe85024669f32552 with matching claimed hash; still verify on exact object and repair only provenance. SYS-012 candidate is missing from reported refs; replace rather than guess.

## Repair packages / dependency ownership

1. P0 sales permissions (M01): SAL-016/017. Direct source check at baseline `sales_page_cart_panel.dart:51-100` has no canSell checks for increment/decrement/text/delete; `sales_page_credit_notes_returns.dart:202-219` and `sales_page_shortcuts_cart.dart:138-174` lack handler gate. Cover alternate shortcuts and unchanged cart. SAL-003 is gated at cart panel lines 249-257; review candidate fixture and exact gate before acceptance.
2. P0 accounting atomicity and accuracy (M01): QUO-002 commit/link recovery; ACC-001/002/003/004/011/015/020/021/022 audit/write boundary; RPT-008/009 reversal-date cutoff; accounting master/cheque/depreciation sync under OD-021. Preserve journal balancing, no duplicate posting and company isolation. Shared SQLite/outbox code must have one explicit owner before edits.
3. P0 store/inventory/manufacturing atomicity (M02): profile, security/catalog, inventory count and manufacturing order state before durable save, outbox and cache consistency; enforce concurrency boundary, compare actual persisted rows, in-memory state and event cardinality after fault. Do not rewrite entire persistence layer without coordination.
4. P0 system/recovery/security (M03): Direct and LAN pairing/recovery, reset and snapshot marker/ACK, local outbox, Drive multikey settings, database administration/audit, unauthorized credential/actions, tombstone cleanup. Preserve previous identity and data on failure, or use an explicitly agreed durable recovery state. No uncontrolled server/production call.
5. P1 evidence lane: check precise selector/hash, retrieve archived witnesses on immutable refs; test candidate must drive exact operation and independently check outcome. Calculations require fixture-derived expected values, including artifact values for PDF/print. No runtime PASS until execution is authorized.

## Owner decision proposals (NOT approved)

### D01: Replay of profile, user, role, brand and BOM/order edits or creates (27 keys)

Use a stable request ID across a retry; distinct intentional creates get new IDs even when values match. Repeated identical edits should not add a duplicate business event; confirm whether an intentional audit-only no-op is required. Preserve authorization and version semantics.

`SET-001.retry_idempotency`, `SET-002.retry_idempotency`, `SET-003.retry_idempotency`, `SET-004.retry_idempotency`, `SET-005.retry_idempotency`, `SET-006.retry_idempotency`, `SET-007.retry_idempotency`, `SET-008.retry_idempotency`, `SET-012.retry_idempotency`, `SET-014.retry_idempotency`, `SET-015.retry_idempotency`, `SET-020.retry_idempotency`, `SET-022.retry_idempotency`, `SEC-001.retry_idempotency`, `SEC-004.retry_idempotency`, `SEC-005.retry_idempotency`, `SEC-007.retry_idempotency`, `SEC-008.retry_idempotency`, `SEC-010.retry_idempotency`, `SEC-011.retry_idempotency`, `SEC-012.retry_idempotency`, `SEC-013.retry_idempotency`, `PRD-007.retry_idempotency`, `MFG-001.retry_idempotency`, `MFG-002.retry_idempotency`, `MFG-005.retry_idempotency`, `MFG-006.retry_idempotency`.

### D02: Stock, manufacturing movement and quotation intent (6 keys)

Same intent cannot double-post quantity, cost, linkage or journal; use operation ID and optimistic version as appropriate. Distinct intentional operations remain valid. Keep audit trail.

`QUO-005.retry_idempotency`, `INV-006.retry_idempotency`, `INV-008.retry_idempotency`, `INV-009.retry_idempotency`, `INV-018.retry_idempotency`, `INV-019.retry_idempotency`.

### D03: Receipt, label, print and export (6 keys)

Do not duplicate dispatch on overlapping clicks or retry a known accepted print request. A failed pre-dispatch request may retry; explicit Reprint is a separate intent. Unknown spooler outcome requires visible uncertainty/retry choice; do not promise physical exactly-once printing.

`BAR-002.retry_idempotency`, `BAR-002.concurrency`, `BAR-002.restart`, `CSH-012.retry_idempotency`, `CSH-012.concurrency`, `INV-025.retry_idempotency`.

### D04: Draft-cart/layout and indexed transient actions (5 keys)

Unposted cart and transfer draft are not posted transactions. Decide draft retention after restart and layout conflict rule; preserve held-cart durable contract separately. If transient-only, approve axis applicability through registry governance rather than marking unsupported tests passed.

`SAL-014.concurrency`, `SAL-015.restart`, `INV-031.invalid_boundary`, `INV-031.physical_reads_writes`, `INV-031.reversal`.

### D05: Date boundaries and reports (3 keys)

Reject reversed date ranges with clear validation and no writes; preserve ordered range including applicable cutoff/timezone. Aging as-of report includes original until actual reversal date; reconcile with existing accounting rules.

`ACC-020.invalid_boundary`, `RPT-004.invalid_boundary`, `RPT-017.invalid_boundary`.

### D06: Backup, selected restore, and merge (4 keys)

Selected restore changes only explicitly selected sections plus documented mandatory dependencies; preview those dependencies and preserve all unselected data. Decide whether Merge is a distinct visible Settings action or an indexed domain-only operation.

`SYS-002.cross_module`, `SYS-002.reversal`, `SYS-003.normal`, `SYS-003.permissions`.

### D07: Device, host, pairing, wipe and upload retries (6 keys)

Same command ID is replay-safe and does not repeat wipe/identity rotation, host transition or upload. Explicit new one-time code/new backup is separate intent. Use provider/peer reconciliation for ambiguous outcomes, not mocked exactly-once promises.

`SYS-007.retry_idempotency`, `SYS-018.retry_idempotency`, `SYS-019.retry_idempotency`, `SYS-022.retry_idempotency`, `SYS-032.retry_idempotency`, `SYS-044.retry_idempotency`.

### D08: Permissions and diagnostics (10 keys)

Use least privilege: viewing cannot trigger mutation, export protected data without permission, reveal pairing secrets, or clean logs. Define trace durability and important-log retention; destructive cleanup must be explicitly authorized; classify nonreversible operations with documented recovery.

`SEC-014.permissions`, `SYS-043.physical_reads_writes`, `SYS-043.failure_atomicity`, `SYS-043.restart`, `AUX-040.reversal`, `AUX-041.reversal`, `AUX-045.permissions`, `AUX-050.permissions`, `AUX-076.permissions`, `AUX-077.permissions`.

### D09: Migrations, recovery, secure storage and startup synchronization (9 keys)

Prefer forward recovery or verified pre-migration backup restore for irreversible schema/cost migration; never restore secrets to plaintext JSON. Define which startup changes must replicate to same-company peers and which are local-only; require receiver/readback for real sync obligations.

`AUX-015.reversal`, `AUX-015.sync`, `AUX-061.sync`, `AUX-063.reversal`, `AUX-063.sync`, `AUX-064.sync`, `AUX-072.reversal`, `AUX-073.reversal`, `AUX-080.reversal`.

## Next-stage execution contract (recommendation, pending owner approval)

- Authorize only scoped fixes with existing contract, on separate M01/M02/M03 branches from current central review checkpoint; preserve existing delivery tips read-only. Assign explicit shared-file ownership and integrate in dependency order. Do not re-review already accepted coverage by default.
- Prioritize P0 business integrity/security, then evidence/provenance and unresolved routes. Resolve decision-group dependencies once; work in parallel elsewhere rather than block entire architect on one question. Deliver small independent commits with exact requirement IDs, source/selector/hash, preimage/postimage assertions and limitations. No new central acceptance without central review.
- Keep NOT_RUN, no tests/Analyzer/Build/app/Actions and no merge to main pending separate authorization. Source-level review is not final product validity. Keep unresolved rows open, never mark N/A without approved index correction. Report net new verified witnesses and actual repairs, not review-only counts.

Full 403-row machine-readable work routing: `R2_REMEDIATION_ROUTING_2026-12-27.csv`.
