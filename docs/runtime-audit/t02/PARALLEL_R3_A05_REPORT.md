# A05 — T02 Round 3 review report

## Scope and method

Reviewed the exact 25 A05 rows in `PARALLEL_R3_ASSIGNMENTS.csv` at central commit `6f3c8c051bda6009064dfb4dcb96a6621bf695bd`. The immutable application/test tree is `3c35b69e9b701540b6454530f9715f19e36290f5`. The branch began at its pinned R2 head `e618d900cf292f31c37a7e713192de7d0b518e77`; the earlier R3 checkpoint is included in this branch.

Read the R3 protocol, the R2 central quality gate at the requested commit, the original R1 protocol and each assigned R2 evidence row from its exact owner commit. Followed current source call paths, fixtures, independent assertions and persistence behavior. Luna 6 High was not available to this root session. Review was performed without workers. No tests, analyzer, build, app or actions were run. All evidence execution values are `NOT_RUN`.

## Reconciliation

| R2 owner and prior disposition | Assigned | R3 valid | R3 defect | R3 inconclusive | Transition |
|---|---:|---:|---:|---:|---|
| A05 — inconclusive | 9 | 2 | 0 | 7 | `MFG-004.normal` and `MFG-004.invalid_boundary` moved to valid; the other seven remain inconclusive. |
| A03 — valid | 16 | 14 | 2 | 0 | 14 remain valid; `QUO-001.failure_atomicity` and `QUO-001.invalid_boundary` moved to defect. |
| **Total** | **25** | **16** | **2** | **7** | **25 reviewed; 0 pending.** |

The final classifications are `REVIEWED_VALID_NOT_RUN` (16), `REVIEWED_DEFECT_NOT_RUN` (2) and `REVIEWED_INCONCLUSIVE_NOT_RUN` (7). There are zero duplicate IDs and zero foreign IDs. No additional case outside the assignment was reviewed, including `QUO-001.retry_idempotency`.

## Findings

### New production defect roots

- **`R3-A05-D001` — quotation create failure atomicity.** A trigger-aborted `sale_quotations` insert is expected by the existing witness to leave no cached quote, durable quote or sync event (`test/runtime_audit_w08_quotation_delivery_behavior_test.dart:107-127`). The production function adds the quote to `_saleQuotations` and stages the sync event before awaiting `_saveDirty` (`lib/data/app_store_sales_returns.dart:58-65`). The SQLite hot path removes staged buffers and starts business-row and sync writes independently under `Future.wait` (`lib/data/app_store_persistence_sync_core_dirty_writes.dart:391-398,463-480`). It has no rollback of the already-published in-memory quote. This defect affects `QUO-001.failure_atomicity`; the exact source/witness mismatch is recorded in the CSV. No repair was made.
- **`R3-A05-D002` — quotation finite numeric validation.** The create path maps a non-finite discount to zero (`lib/data/app_store_sales_returns.dart:17-18`) and validates item quantity/price only with `<= 0` and `< 0` comparisons (`:23-25`), which do not reject NaN. The existing invalid-input witness covers empty items, missing product and excessive discount, but not these non-finite values (`test/runtime_audit_quotation_delivery_test.dart:61-75`). This is a source-level financial boundary gap affecting `QUO-001.invalid_boundary`; no runtime behavior is claimed. No repair was made.

### Remaining inconclusive cases

- `AUX-005.concurrency`: the service overlap witness does not drive the mounted send/retry actions across the page’s pre-await `_sending` window.
- `AUX-019.failure_atomicity`: existing evidence does not inject secure-storage failure and independently inspect the already-written preferences.
- `AUX-046.concurrency`: evidence overlaps conversation exchange, not the indexed async reopen/load route and selected conversation state.
- `CSH-008.concurrency`: evidence overlaps legacy materialization, not concurrent cash history/detail reads in the mounted panel.
- `MFG-004.cross_module`: the witnesses use product fallback cost; neither supplies an inventory batch whose valuation is read by the estimator.
- `MFG-004.permissions`: direct service call succeeds under empty grants, whereas the page has a route gate; no mounted restricted/allowed route witness establishes the user path.
- `MFG-004.physical_reads_writes`: the witness checks BOM row count remains unchanged, but does not independently inspect the cost-source rows read by the estimator.

### Supported valid cases

The six `CUS-006` axes were traced through the existing accounting domain, ledger read/projection services, `CustomersPage`, shared ledger sheet and statement dispatch. The W2 mounted witness ties an exact SQLite transaction row to displayed balance/reference/note, checks the empty ledger, prints through an observer, and checks permitted and denied controls. The W06 calculation witness adds customer credit polarity (`36.25` credit produces `-36.25` balance) and independently compares the SQL debit-minus-credit aggregate.

For the quotation axes still classified valid, the evidence now cites the actual `createSaleQuotation` implementation and the actual dirty-write persistence path. It covers successful amount calculation, one-store concurrent distinct creates, quote-to-sale/stock effects, service permission denial, direct SQL/reopen reads, restart and successful sync event. Scope details and uncovered boundaries are recorded per row; the successful axes do not cancel the two separate defects above.

For manufacturing, `MFG-004.normal` is supported by direct calls to the estimator that return `10.5` from three units at cost `7` over two output units, with the original BOM snapshot preserved. `MFG-004.invalid_boundary` is supported by the explicit zero-output estimate returning `0` and an unchanged persisted BOM row count. Both current witnesses do call the estimator; the cost and boundary checks are at `test/runtime_audit_w13_manufacturing_test.dart:134-165` and `test/runtime_audit_t01c_m02_w1_bom_cost_estimate_test.dart:12-54`.

## Integrity and timing

- Assigned: 25; reviewed: 25; pending/unreviewed: 0.
- Result totals: 16 valid, 2 defect, 7 inconclusive.
- Defect roots: 2 unique (`R3-A05-D001`, `R3-A05-D002`), affecting the two quotation rows listed above.
- Duplicate IDs: 0; foreign IDs: 0; all execution fields: `NOT_RUN`.
- Elapsed review/documentation time at this report revision: 14 minutes 10 seconds (20:33:29–20:47:39 UTC), about 1.76 assigned cases per minute. This is below the 60-minute target; all 25 cases were substantively reviewed and the protocol permits early delivery when assigned cases are done. No runtime or automated verification was performed.
- Only `PARALLEL_R3_A05_EVIDENCE.csv` and this report were added/updated for R3. R1/R2 evidence, tests, production files, Main and the central register/assignments were not modified. No merge, rebase or force-push was performed.
- These are architect review dispositions, not central acceptance or runtime PASS, and do not close T02/T03.
