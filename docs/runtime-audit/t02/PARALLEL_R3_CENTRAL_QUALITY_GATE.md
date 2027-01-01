# T02 parallel R3 — central quality gate (2027-01-02)
State: **CANDIDATE_ONLY / NOT_RUN / NO REPAIR AUTHORIZATION**. This is an additive overlay on R2, not acceptance of runtime behavior or a change to REVIEW_REGISTER.

## Reproducible baseline and scope
- Central base: `f5bb0e0075d66ba841978a7e150d3f2a2fe77fd6`; pinned source/test base: `3c35b69e9b701540b6454530f9715f19e36290f5`; R3 protocol/assignment: `6f3c8c051bda6009064dfb4dcb96a6621bf695bd`.
- A01: `1d9fbef2cbcb086f999fd92ae84ca37006036fd3` (`audit/t02/parallel-r1-a01`).
- A02: `e8e9dbca692e0109012133e4c05524622e494ddb` (`audit/t02/parallel-r1-a02`).
- A03: `b539436655e2f50a89207050f7cc4ee211d560c0` (`audit/t02/parallel-r1-a03`).
- A04: `6627e8fced43bb00ca61be4f268aeb21d311769c` (`audit/t02/parallel-r1-a04`).
- A05: `185f89544fd3d5323455ca28d57987d037f95d2f` (`audit/t02/parallel-r1-a05`).
- A06: `e1668f8833acfe32499bda44036c95fdc72a382e` (`audit/t02/parallel-r1-a06`).
- All 170 assigned IDs present once; no out-of-scope IDs, old-status mismatches or non-NOT_RUN executions. Pinned branch comparisons contain audit documentation only; no source/test changes. Compared exact current baseline, not branch names alone.
- Checked 734 recognized path references, 204 distinct existing source/witness files, 821 stated line ranges; zero missing files or out-of-bounds R3 locators. A historical T01 locator discussed in A03's prose is beyond EOF, not an R3 locator.
- Technical review: examined all reported defect roots and contradictory witness/production patterns; sampled bounded valid claims and inspected inconclusive reasons. Structural checks apply to all 170; this is **not** a second exhaustive independent semantic proof for all 170. Retained valid dispositions remain candidates; reference existence does not prove behavior.

## Reconciliation
| Architect | Reported valid/defect/inconclusive | Central candidate valid/defect/inconclusive |
|---|---:|---:|
| A01 | 12 / 0 / 15 | 12 / 0 / 15 |
| A02 | 21 / 1 / 7 | 21 / 1 / 7 |
| A03 | 18 / 1 / 7 | 16 / 2 / 8 |
| A04 | 35 / 2 / 0 | 34 / 2 / 1 |
| A05 | 16 / 2 / 7 | 16 / 2 / 7 |
| A06 | 15 / 4 / 7 | 15 / 4 / 7 |
| Total | 117 / 10 / 43 | 114 / 11 / 45 |

R2 outside focus: 2,488 valid candidates + 88 defect candidates = 2,576. Combine with central R3: **2,602 valid candidates / 99 defect candidates / 45 inconclusive = 2,746**. No blanket acceptance. R1 benchmark 661, earlier limited 18, one Windows gate, and two N/A are separate and unchanged.

## Three central corrections
1. CUS-003.concurrency -> DEFECT, existing R3-A03-D001: Commerce API directly calls deleteCustomer (app_store_domains_commerce.dart:103-104). app_store_catalog_parties_expenses_catalog_parties.dart:5-34 tombstones and stages every call; app_store_catalog_parties_expenses.dart:44-55 retains ID in index; outbox.dart:243-329 appends a fresh envelope. Concurrent witness runtime_audit_w06_customer_expense_behavior_test.dart:506-523 expects one event, while runtime_audit_t01c_m01_w1_customer_delete_replay_test.dart:33-57 expects two events. Static contradiction, not test execution.
2. QUO-004.concurrency -> INCONCLUSIVE: quotations_page.dart:149-165 direct print callback; runtime_audit_t01c_m01_w1_quotation_print_test.dart:155-191 only one print. R3 prose explicitly admits unresolved. Need defined identical intent vs distinct print and overlap witness; no unsupported defect assertion.
3. PUR-012.failure_atomicity -> INCONCLUSIVE: payment_voucher_service_methods_03.dart:540-781 transaction is favorable, but witness at runtime_audit_purchase_return_refund_race_test.dart:712-840,891-956 exercises replay/race, not targeted cash-ledger abort. The existing refund fault at 331-362 targets refundPurchaseCash, not refundPurchaseReturnCash. Need exact route/rollback/retry witness; not evidence of a defect.

## Eleven defect candidates, seven implicated IDs (six new plus existing R2-A04-D003)
- QUO-002.calculation / R3-A02-D001: quotations_page.dart:418-435,499-507,540-542 displays raw default-currency amounts under selected currency; app_store_sales_returns.dart:4-68 persists raw values/currency, app_store_sales_returns_create_sale.dart:78-102 converts base to invoice currency. Nonunit FX mismatch; pin denomination/rate convention before repair. QUO-001.calculation remains bounded USD-only candidate (no wider FX assurance).
- CUS-003.retry_idempotency and concurrency / R3-A03-D001: duplicate customer-delete durable events as above.
- PUR-010.failure_atomicity / R2-A04-D003: app_store_purchases_reversal.dart:210-235 commits business before separate outbox save. Extend existing W01; no independent duplicate repair.
- PUR-012.invalid_boundary / R3-A04-D001: payment_voucher_service_methods_03.dart:17-26,540-596 maps nonfinite explicit refund to null/full-amount path; app_store_warehouse_cash_transfers_refunds.dart:662-733 forwards. Reject malformed explicit values before receipt/writes without rejecting legitimate omission.
- QUO-001.failure_atomicity / R3-A05-D001: app_store_sales_returns.dart:58-65 prepublishes quote/sync; app_store_persistence_sync_core_dirty_writes.dart:391-398,463-479 flush separately. Witness runtime_audit_w08_quotation_delivery_behavior_test.dart:107-127. Coordinate F00 shared recovery.
- QUO-001.invalid_boundary / R3-A05-D002: app_store_sales_returns.dart:17-25 comparison admits nonfinite quantities/prices, discount normalized; explicit policy/finite validation before effects.
- AUX-075.cross_module/normal/physical_reads_writes/restart / R3-A06-D001: lan_sync_service_io.dart:141-171,285-304,331-342 materializes legacy host; sync_monitoring_section_split_01.dart:151-154,167-198 compares map length and may skip settings.save on same cardinality; valid empty Direct response (direct_control_plane_service_methods_04.dart:570-625). Use canonical content comparison, preserve unconfigured/failure and host security guards.
- PRD-009 scope remains indexed category/unit replacement. Brand route gap remains separate as recorded by T01; no invented brand coverage.

## Repair plan overlay (planning only)
Read existing PARALLEL_R2_REPAIR_PLAN.md, CASE_MAP, WORKSTREAMS and FILE_OWNERSHIP with the three R3 CSVs in this directory. Original 88 + 11 = 99 unique candidate cases, 33+6=39 namespaced IDs (not independent fixes), 25+4=29 coordinated workstreams. Preserve F00 central design and its reserved shared files. W01 + PUR-010.failure_atomicity (41 linked cases); W08 + both QUO-001 R3 cases (3 linked). W26 quote currency A03; W27 customer delete A03; W28 purchase-return refund validation A04; W29 legacy registry migration A06. W26 follows W08/F00; W27/W28 follow F00; W29 independent. Proposed ownership A01 11, A02 8, A03 20, A04 38, A05 6, A06 16. Review owner is not necessarily repair owner. Preserve exclusive R2 file reservations; R3_FILE_DELTA adds only new proposed reservations; shared outbox/dirty writes/commerce remain CENTRAL. Direct-control-plane source is read-only unless CENTRAL explicitly changes reservation. Files not listed remain read-only; no new edit authorization. Before issuing repair orders, central must confirm exact file list and F00 contract; do not parallelize overlapping routes/files.
 
## Next action
45 inconclusive IDs remain in CENTRAL_DISPOSITIONS: resolve missing exact witness, business contract or boundary with targeted witness authoring (NOT_RUN) or specific policy decision, not a fourth blanket re-review. Keep these separate from defect fixes; no fabricated closure. Then coordinate the 99-case remediation, with actual Windows execution only after owner authorizes it. No app, test, analyzer, build, Actions, Main or CI changes; no test executions; all NOT_RUN. Central register and previous reports remain intact.
