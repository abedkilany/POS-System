# M01 Architect Delivery Review

## Scope and baseline

- Branch: `audit/t01c/next/arch-m01-r2`
- Base commit: `cd777be4f72ff52064c5c1b230ab7a16f04b9c5a`
- Canonical inputs reviewed: `CHECKPOINT.md`, `HANDOVER.md`, `requirements.csv`, `gaps.csv`, and `evidence.json` under this directory.
- Open M01 mandatory rows at the base: 100 (35 `PARTIAL`, 50 `MISSING`, 15 `BLOCKED`). The canonical ledger has not been edited in this branch.
- All candidates remain `NOT_RUN`. No test, Analyzer, Build, app, or Actions command was run.
- This file is an independent review artifact; it does not change a canonical status or imply acceptance.

## Independent review findings

- Earlier worker paths cited by the canonical rows are often absent from this checkout. Those references remain historical until the exact candidate is available and its source revision is verified.
- Existing W03/W04 accounting tests include valuable retry/reversal/readback cases, but they do not establish the missing cross-module contracts for cheque and accounting master-data synchronization.
- Several open candidates are defect witnesses, not passing safety evidence: late audit writes can leave prior writes committed; accounting aging drops reversed history without applying a reversal-date cutoff; supplier edits and expense catalog updates can update memory or enqueue sync before persistence succeeds; some retry assertions conflict with current source ordering.
- Read-only PDF/report paths need fixture-derived output assertions; a nonempty PDF or service invocation alone does not prove calculation. No byte-level content contract was inferred.
- Where behavior depends on product policy (quick-grid concurrency and restart, draft-cart lifetime, repeat quotation product selection, report invalid-date boundaries, cross-session print dedupe, receipt retry semantics), the decision is recorded as unresolved rather than inferred.

## Blocked rows requiring application repair or explicit contract

| Requirement | Existing blocker | Review disposition |
| --- | --- | --- |
| `QUO-002.failure_atomicity` | `IMPLEMENTATION_QUOTE_LINK_AFTER_SALE_COMMIT` | SalePostingService commits the invoice and stock before convertSaleQuotationToSale separately saves the quotation link and convert event. At the indexed link-write failure the posted invoice can survive with a draft quotation. The inspected conversion path has no atomic rollback or linked recovery for that failure. Production changes or an authorized recovery disposition are needed. |
| `ACC-001.failure_atomicity` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | Account insert and notification precede the separately awaited audit insert without an enclosing write transaction. A late audit failure can leave a persisted account after the create call fails. |
| `ACC-002.failure_atomicity` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | The update and notification precede the separately awaited audit insert without an enclosing transaction. Rejection before the update does not show rollback after a late failure. |
| `ACC-003.failure_atomicity` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | The active flag and version update and notification precede a separately awaited audit insert without an enclosing transaction. A failed audit can leave the new status. |
| `ACC-004.failure_atomicity` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | The soft delete and notification precede a separately awaited audit insert without an enclosing transaction. A failed audit can leave the hidden account. |
| `ACC-015.failure_atomicity` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | The allowed master-data table insert commits and emits notification before the independent audit insert. A first-insert failure cannot establish rollback after a late audit failure. |
| `ACC-015.sync` | `ACCOUNTING_MASTER_SYNC_IMPLEMENTATION` | OD-021 requires authorized same-company synchronization. The existing full-store export confirms that the audited collection registry omits the two master-data families. The contradictory positive scenario was removed. Implementation evidence or a separately authorized application change is needed to prove delivery. |
| `ACC-020.invalid_boundary` | `ACCOUNTING_PERIOD_DATE_POLICY` | Preserve UTC dates for an ordered range as characterization. The app dialog supplies an ordered month internally and the service stores supplied bounds without defining a reversed-range policy. Obtain the authoritative boundary decision before asserting a rejection or normalization. |
| `ACC-020.failure_atomicity` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | The reviewed trigger fails the first write only. The durable accounting-period insert and notification occur before a separately awaited audit insert, with no transaction covering both. Full commit-stage rollback is unsupported. |
| `ACC-021.failure_atomicity` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | The exact cost-center route inserts and emits notification before a separately awaited audit insert. A late audit error can leave the cost center persisted; the existing source cannot establish atomicity. |
| `ACC-021.sync` | `ACCOUNTING_MASTER_SYNC_IMPLEMENTATION` | OD-021 requires authorized same-company synchronization. The existing full-store export confirms that the audited collection registry omits the two master-data families. The contradictory positive scenario was removed. Implementation evidence or a separately authorized application change is needed to prove delivery. |
| `ACC-022.failure_atomicity` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | The exact accounting-branch route inserts and emits notification before a separately awaited audit insert. A late audit error can leave the accounting branch persisted; the existing source cannot establish atomicity. |
| `ACC-022.sync` | `ACCOUNTING_MASTER_SYNC_IMPLEMENTATION` | OD-021 requires authorized same-company synchronization. The existing full-store export confirms that the audited collection registry omits the two master-data families. The contradictory positive scenario was removed. Implementation evidence or a separately authorized application change is needed to prove delivery. |
| `RPT-008.reversal` | `IMPLEMENTATION_AGING_CUTOFF_OMITS_REVERSED_ORIGINAL` | Customer and supplier aging SQL excludes an original as soon as any posted reversal exists, without a reversal-date cutoff. The previously proposed historical preservation assertion needs a corrected production path or an authoritative approved boundary. |
| `RPT-009.reversal` | `IMPLEMENTATION_AGING_CUTOFF_OMITS_REVERSED_ORIGINAL` | Customer and supplier aging SQL excludes an original as soon as any posted reversal exists, without a reversal-date cutoff. The previously proposed historical preservation assertion needs a corrected production path or an authoritative approved boundary. |

## Open requirement inventory

The table mirrors open M01 rows from `requirements.csv` at the base commit. Candidate path/selector values are pointers for review only; none was executed in this delivery.

| Requirement | Status | Reason code | Candidate test evidence |
| --- | --- | --- | --- |
| `CUS-007.calculation` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `CUS-007.retry_idempotency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `CUS-007.concurrency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `CUS-008.calculation` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `CUS-008.retry_idempotency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `SUP-002.retry_idempotency` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `SUP-006.calculation` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `SAL-003.permissions` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_architect_m01_sales_permissions_test.dart` — `AUD-T01C-M01-SAL003-PERMISSION sales viewer cannot restore a held cart` (new, unrun) |
| `SAL-004.restart` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w01_sales_behavior_test.dart#L1866` — `AUD-T01C-W01-0044 cleared draft remains empty after SQLite restart` |
| `SAL-013.calculation` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `SAL-014.permissions` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w01_sales_behavior_test.dart#L2416` — `AUD-T01C-W01-0059 view-only role cannot edit quick-grid layout` |
| `SAL-014.concurrency` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w01_sales_behavior_test.dart#L2151` — `AUD-T01C-W01-0052 concurrent quick-grid saves persist one tile` |
| `SAL-015.physical_reads_writes` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w01_sales_behavior_test.dart#L477` — `AUD-T01C-W01-0010 quick tile adds, changes quantity, and removes cart line` |
| `SAL-015.restart` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w01_sales_behavior_test.dart#L1897` — `AUD-T01C-W01-0045 unposted cart add and quantity change do not survive restart` |
| `SAL-016.permissions` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w01_sales_behavior_test.dart#L2447` — `AUD-T01C-W01-0060 view-only role cannot change cart quantity` |
| `SAL-017.permissions` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w01_sales_behavior_test.dart#L2480` — `AUD-T01C-W01-0061 view-only role cannot remove cart line` |
| `SAL-019.calculation` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `SAL-019.cross_module` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w01_sales_behavior_test.dart#L1419` — `AUD-T01C-W01-0033 invoice sharing sends the built PDF and changes no sale data` |
| `SAL-019.retry_idempotency` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w01_sales_behavior_test.dart#L1419` — `AUD-T01C-W01-0033 invoice sharing sends the built PDF and changes no sale data` |
| `SAL-019.restart` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w01_sales_behavior_test.dart#L1593` — `AUD-T01C-W01-0038 invoice PDF sharing works from a reopened sale` |
| `QUO-002.failure_atomicity` | `BLOCKED` | `IMPLEMENTATION_QUOTE_LINK_AFTER_SALE_COMMIT` | No current candidate path/selector in the canonical row. |
| `QUO-005.retry_idempotency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `DLV-003.retry_idempotency` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `DLV-004.retry_idempotency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `PUR-001.retry_idempotency` | `PARTIAL` | `WORKSTATION_SUBMISSION_SCOPE` | `test/runtime_audit_w02_purchase_gap_cases_test.dart#L193` — `workstation suppresses a second in-flight draft submission` |
| `PUR-004.retry_idempotency` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `PUR-005.retry_idempotency` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `PUR-005.concurrency` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `PUR-012.retry_idempotency` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `PUR-012.concurrency` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `PUR-014.calculation` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `PUR-014.retry_idempotency` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w02_purchase_gap_cases_test.dart#L1118` — `purchase PDF retries and overlapping builds leave business rows intact` |
| `EXP-001.retry_idempotency` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `EXP-001.failure_atomicity` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w05_expense_lifecycle_test.dart#L149` — `[AUD-T01C-W05-023] failed draft persistence leaves no SQLite row` |
| `EXP-009.reversal` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w05_expense_refund_test.dart#L171` — `[AUD-T01C-W05-033] reversing a refund restores drawer cash and retains refund audit rows` |
| `EXP-010.calculation` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-010.retry_idempotency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-011.calculation` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-011.retry_idempotency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-012.concurrency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-012.failure_atomicity` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-013.failure_atomicity` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-014.failure_atomicity` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-015.retry_idempotency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-015.concurrency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-015.failure_atomicity` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-016.failure_atomicity` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-017.failure_atomicity` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-018.retry_idempotency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-018.concurrency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `EXP-018.failure_atomicity` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `CSH-001.reversal` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `CSH-002.reversal` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `CSH-011.calculation` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `CSH-012.calculation` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `CSH-012.retry_idempotency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `CSH-012.concurrency` | `MISSING` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_t01c_m01_w3_cash_receipt_print_test.dart#L115` — `AUD-T01C-M01-W3-CSH012-CONCURRENCY` |
| `ACC-001.failure_atomicity` | `BLOCKED` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | No current candidate path/selector in the canonical row. |
| `ACC-002.retry_idempotency` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `ACC-002.failure_atomicity` | `BLOCKED` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | No current candidate path/selector in the canonical row. |
| `ACC-003.failure_atomicity` | `BLOCKED` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | No current candidate path/selector in the canonical row. |
| `ACC-004.failure_atomicity` | `BLOCKED` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | No current candidate path/selector in the canonical row. |
| `ACC-008.retry_idempotency` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w04_cash_cheque_behavior_test.dart#L780` — `concurrent cash location retries with one code leave one location` |
| `ACC-010.retry_idempotency` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w04_cash_cheque_behavior_test.dart#L1388` — `concurrent payment account creation retries keep one account record` |
| `ACC-011.failure_atomicity` | `PARTIAL` | `CANDIDATE_AXIS_UNPROVEN` | `test/runtime_audit_t01c_m01_w3_cheque_audit_failure_test.dart#L10` — `cheque remains persisted when its audit insert fails` |
| `ACC-011.sync` | `MISSING` | `IMPLEMENTATION_ACCOUNTING_CHEQUE_SYNC_MISSING` | `test/runtime_audit_t01c_m01_w3_cheque_sync_gap_test.dart#L15` — `created cheque is absent from accounting sync snapshot families` |
| `ACC-012.failure_atomicity` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w04_cash_cheque_behavior_test.dart#L1068` — `settled or bounced cheques cannot transition twice` |
| `ACC-012.reversal` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `ACC-012.sync` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `ACC-013.failure_atomicity` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w04_cash_cheque_behavior_test.dart#L1068` — `settled or bounced cheques cannot transition twice` |
| `ACC-013.reversal` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `ACC-013.sync` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `ACC-014.reversal` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w03_accounting_behavior_test.dart#L999` — `closed period blocks reversal without changing the original journal` |
| `ACC-015.failure_atomicity` | `BLOCKED` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | No current candidate path/selector in the canonical row. |
| `ACC-015.sync` | `BLOCKED` | `ACCOUNTING_MASTER_SYNC_IMPLEMENTATION` | No current candidate path/selector in the canonical row. |
| `ACC-016.retry_idempotency` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w03_accounting_behavior_test.dart#L1158` — `default VAT setting enforces permissions, clamps boundaries and persists repeat updates` |
| `ACC-017.reversal` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `ACC-017.sync` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `ACC-018.reversal` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `ACC-018.sync` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `ACC-019.sync` | `MISSING` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_t01c_m01_w2_all_asset_depreciation_reversal_test.dart#L13` — `AUD-T01C-M01-W2-ACC019-REVERSAL all-assets depreciation reversal preserves linked equal-and-opposite journal history` |
| `ACC-020.invalid_boundary` | `BLOCKED` | `ACCOUNTING_PERIOD_DATE_POLICY` | No current candidate path/selector in the canonical row. |
| `ACC-020.failure_atomicity` | `BLOCKED` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | No current candidate path/selector in the canonical row. |
| `ACC-021.failure_atomicity` | `BLOCKED` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | No current candidate path/selector in the canonical row. |
| `ACC-021.sync` | `BLOCKED` | `ACCOUNTING_MASTER_SYNC_IMPLEMENTATION` | No current candidate path/selector in the canonical row. |
| `ACC-022.failure_atomicity` | `BLOCKED` | `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | No current candidate path/selector in the canonical row. |
| `ACC-022.sync` | `BLOCKED` | `ACCOUNTING_MASTER_SYNC_IMPLEMENTATION` | No current candidate path/selector in the canonical row. |
| `RPT-004.invalid_boundary` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `RPT-008.reversal` | `BLOCKED` | `IMPLEMENTATION_AGING_CUTOFF_OMITS_REVERSED_ORIGINAL` | No current candidate path/selector in the canonical row. |
| `RPT-009.reversal` | `BLOCKED` | `IMPLEMENTATION_AGING_CUTOFF_OMITS_REVERSED_ORIGINAL` | `test/runtime_audit_aging_reversal_cutoff_test.dart#L233` — `supplier aging preserves a payable until its reversal date` |
| `RPT-017.invalid_boundary` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `AUX-029.failure_atomicity` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `AUX-030.retry_idempotency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `AUX-030.concurrency` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `AUX-030.failure_atomicity` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `AUX-030.restart` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `AUX-060.invalid_boundary` | `PARTIAL` | `HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF` | No current candidate path/selector in the canonical row. |
| `AUX-068.failure_atomicity` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `AUX-068.reversal` | `MISSING` | `NO_WORKER_CLAIM` | No current candidate path/selector in the canonical row. |
| `AUX-074.reversal` | `PARTIAL` | `AXIS_NOT_INDEPENDENTLY_CERTIFIED` | `test/runtime_audit_w03_accounting_behavior_test.dart#L1306` — `foundation initialization recovers after an aborted default account seed` |

## Completion boundary

The exact 100-row open inventory above remains the current M01 checkpoint. Test-only proposals can be reviewed and published in follow-up commits, but cannot make blocked application behavior pass. The canonical ledger remains unchanged until an authorized central reconciliation; no unrun test is represented as an executed result.

## New test proposal reviewed independently

Added `test/runtime_audit_architect_m01_sales_permissions_test.dart` with three real SalesPage permission selectors:

- `SAL-003.permissions` — `AUD-T01C-M01-SAL003-PERMISSION sales viewer cannot restore a held cart`. The callback is gated by `canSell`; candidate is statically consistent but remains `NOT_RUN`.
- `SAL-016.permissions` — `AUD-T01C-M01-SAL016-PERMISSION sales viewer cannot change cart quantity`. Current source creates the increment callback without a `canSell` guard, so this is a regression expectation for an observed authorization defect and cannot be marked passing.
- `SAL-017.permissions` — `AUD-T01C-M01-SAL017-PERMISSION sales viewer cannot remove a cart line`. Current source likewise leaves the delete callback enabled; this candidate records the gap pending an authorized app fix.

No SAL-013 calculation test was added: the PDF API does not expose a stable rendered amount contract, and nonempty bytes would not prove fixture-derived calculation. No test was run.
