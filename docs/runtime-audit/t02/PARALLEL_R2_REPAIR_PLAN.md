# T02 R2 — coordinated repair preparation | PLAN ONLY | 2027-01-01

## Scope and traceability

Central R2 quality gate 3c32347f6905ec8f7c98b695c3da39275edfe1f5. R3 assignment/protocol snapshot 6f3c8c051bda6009064dfb4dcb96a6621bf695bd remains immutable and running independently. This plan adds no application/test implementation and authorizes no repair yet.

The 88 unique R2 defect candidate cases are mapped once each to a case owner, retaining all 33 original namespaced defect IDs and R2 evidence SHA. 33 IDs are grouped into 25 coordinated workstreams, not 25 verified independent root causes or guaranteed commits. Several cases need more than one workstream; close a case only once after all dependencies are addressed. The 40 rows reported by A03 D001 (12) and A04 D003 (28) share a common business/outbox persistence family. Manufacturing (5 rows) and draft delete (6 rows) are related but not identical mechanisms. Do not patch them with a single indiscriminate global rewrite.

- PARALLEL_R2_REPAIR_CASE_MAP.csv: exact 88 distinct case IDs, original and planned owners, evidence reference, findings and workstream IDs.
- PARALLEL_R2_REPAIR_WORKSTREAMS.csv: 25 workstreams, source/witness defects, priorities, dependencies, exact affected IDs and acceptance contract.
- PARALLEL_R2_REPAIR_FILE_OWNERSHIP.csv: 100 unique, existing candidate paths checked against immutable common Git tree; exclusive proposed owners. This is a reservation plan only, NOT authority to edit every listed file. Unlisted files are read-only until central assigns them explicitly. Candidate witness paths may be wrong selectors; verify actual witness before authoring any change.

The 661 benchmark candidates (including 254 defect-classified rows), earlier 18 central review cases, the Windows gate, R3 results and 2488 other R2-valid candidates are **not** included in this R2 repair queue. Do not treat this as all project defects. A03 report-only D007 / SAL-004.failure_atomicity was not an assigned R2 evidence row; do not add it to 88 or authorize repair without reconciling registry applicability. No final root or candidate acceptance is implied by this plan.

## Proposed packages and ownership

| Case owner | Cases | Candidate files | Coverage |
|---|---:|---:|---|
| A01 | 11 | 9 | security/login/user/role and bootstrap/wipe witnesses |
| A02 | 8 | 9 | inventory costing, stock adjustment, review, supplier prices, quick-grid witness and product cost repair |
| A03 | 15 | 21 | sale creation/edit/cancel/return, held carts, quotation |
| A04 | 36 | 30 | expense/purchase posting, deletion, returns, overpayment refund |
| A05 | 6 | 8 | manufacturing/BOM |
| A06 | 12 | 10 | backup and update/admin witnesses |
| CENTRAL | 0 | 13 | shared transaction/outbox, shared API/settlement contract reservation |
| Total | 88 | 100 | |

AUX-015.concurrency and AUX-015.retry_idempotency move from A06 to A02 because the W11 stock expiry witness and related inventory code already belong to A02. No other case ownership changes. CENTRAL reserves shared files including shared settlement and domain contracts; A03/A04/A05/A02 may request a precisely scoped change but may never edit CENTRAL or another owner's reserved file concurrently. Any additional change requires an explicit central ownership amendment and updated base.

## Execution sequence — not started

### Gate 0: finish R3 and reconcile
Wait for all R3 submissions; compare against exactly 170 assignments; verify static judgments, merge new confirmed repair candidates into this queue and deduplicate against existing concerns. Recheck all 33 IDs, witness vs implementation type, and R2 missing/ambiguous routes before releasing repair orders. Confirm intended settings policy and sale operation protocol, do not invent business rules. Finalize priority and file ownership once actual call chains and new defects are known. Keep R3 review-only branches untouched; no repair in them.

### Foundation F00: central shared persistence contract first
A single designated owner designs the shared boundary, not six independent changes. Read current _persistBusinessAndSync / _persistBusinessChangesAndSync, receipt-backed create intent and dirty flush semantics. Preserve working transactional paths. Choose narrowly compatible atomic writes or durable recovery contract according to actual invariant and call path. Define how failed flush preserves/reconstructs events, queue and sequence, ensures no premature publication, preserves idempotency and handles postcommit failure. Distinct same-value legitimate sales/returns must remain possible. No global change to SQLite/legacy behavior merely for a test. If shared cash/commerce/inventory API signatures must change, CENTRAL coordinates all callers and targeted witnesses on a common new base; no parallel ownership. Foundation must be independently statically audited and frozen before dependent domain edits begin. It does not itself close the 40 W01 cases.

W01-A03 and W01-A04 mean separate domain implementations of the same approved shared W01 design; both consume F00, both need per-case proof, and CENTRAL owns shared contract. W02 is missing durable flush (not just postcommit split), W03 is precommit publication + retry, W04/W05 add request identity and multi-transaction semantics. If required scope changes, pause and replan, do not improvise corrections.

### Wave 1 after F00: independent domain packages
A01 security, A02 inventory/product, A03 sales/quotation, A04 expenses/purchases, A05 manufacturing, A06 backup/admin/witness. A03 and A04 have independent domain files but W01 shared design; no shared source changes outside central. A04's 36 cases are concentrated in shared risk and should be split into sequential checkpoints within its own package if needed, not overlapping independent edits. A06 witness-only tasks can be released independently after Gate 0 if policy resolved. W22 is POLICY-gated (owner confirmation of intended role policy or authoritative established contract); no permission expansion just to match tests. W06 is protocol-contract-sensitive; require actual consumer/legacy compatibility audit. Preserve purchase keyed receipt (createPurchase:15-47,100-166,437-478) rather than reimplementing existing recovery blindly. 

Create separate repair branches only after owner approves execution and central freezes a base. Use [skip ci] commits, separate ownership, no force push or Main/central merge by architects. Check steady evidence checkpoints. If a package cannot fix within authorized files or time, report partial/block and exact change request. No file outside the approved final allowlist.

### Gate 2: central static integration/reconciliation
Verify each change against its workstream contract and case, actual production path, transaction/permission/business invariant, API compatibility and fixture/assertion. Only then record FIX_AUTHORED_NOT_RUN or unresolved/blocked with evidence. Do not count one root repair multiple times or claim 88 closures based on a helper edit. Reconcile version/queue, durable business/financial records, negative/positive/replay boundaries, no collateral changes to existing accepted behavior. Separate code defects from witness defects; do not weaken valid assertions to hide production defects. A fix-authored state is not runtime PASS. T02/T03 remain open.

## Mandatory restrictions
No Tests, Analyzer, Build, application or Actions, no workflow edit, no Main modification/merge, no T01 ledger changes. All executions NOT_RUN. Future authorized runtime Windows-only in isolated database, never real store data. No R3 edits, no repair branches or code changes in this preparation. The next action is owner authorization after Gate 0, not executing this document automatically.
