# A03 — T02 Round 2 substantive review (final)

## Scope and method

Reviewed the assigned A03 cases against the production call paths, SQLite transaction boundaries, shared accounting/stock/payment/sync services, and the cited witness declarations and assertions. Central quality gate was read in full from `audit/t02/review-wave01` at `49ad3b46c20b659bcf357caa7e3c21192c3bab56` via fetch/show only; it was not merged. The evidence records static technical judgments only. No Tests, Analyzer, Build, app, Actions, or runtime execution were performed; every row is `NOT_RUN`. No production or test files, Main, or central register were changed. Existing R1 evidence/report remain intact.

Highest-risk reviewed paths are sale creation/edit/cancellation, return creation/cancellation/edit, sale cash refund, customer/supplier account payments, and startup inventory/document migrations; held-cart and clear-cart paths were also traced. Review followed permissions, authoritative state, stock/batch movements, journals, customer/supplier ledgers, cash, sync queues and exact witness assertions.

## Checkpoint counts

- Assigned: **460**; substantively reviewed and recorded: **460**; not yet reviewed in R2: **0**.
- REVIEWED_VALID_NOT_RUN: **417**.
- REVIEWED_DEFECT_NOT_RUN: **15**.
- REVIEWED_INCONCLUSIVE_NOT_RUN: **28**.
- Defect dispositions are not runtime failures: all remain NOT_RUN.
- Reviewed function groups: AUX-030, AUX-062, AUX-068, AUX-072, AUX-076, AUX-078, CUS-001, CUS-002, CUS-003, CUS-004, CUS-005, CUS-006, CUS-007, CUS-008, DLV-001, DLV-002, DLV-003, DLV-004, QUO-001, QUO-002, QUO-003, QUO-004, QUO-005, QUO-006, SAL-001, SAL-002, SAL-003, SAL-004, SAL-005, SAL-006, SAL-007, SAL-008, SAL-009, SAL-010, SAL-011, SAL-012, SAL-013, SAL-014, SAL-015, SAL-016, SAL-017, SAL-018, SAL-019, SAL-020, SUP-001, SUP-002, SUP-003, SUP-004, SUP-005, SUP-006. No non-A03 IDs.

## Defects found

- **R2-A03-D001 — outbox persistence is outside the business commit.** SQLite business effects commit before sale/return/cancel/edit mutations stage and persist sync records. The shared hot path clears dirty staging buffers before its independent async event/queue writes finish. A write error can return failure after durable business commit, leave an incomplete outbox, and make retry reject instead of reconstructing the missing event. Affected: SAL-001.failure_atomicity, SAL-001.retry_idempotency; SAL-005.failure_atomicity, SAL-005.retry_idempotency; SAL-006.failure_atomicity, SAL-006.retry_idempotency; SAL-007.failure_atomicity, SAL-007.retry_idempotency; SAL-008.failure_atomicity, SAL-008.retry_idempotency; SAL-010.failure_atomicity, SAL-010.retry_idempotency.
- **R2-A03-D002 — sale cancellation sync operation disagrees with its explicit witness.** SQLite-authoritative branch records `cancel`; serializer preserves it while host witness requires `sale_cancel`. Affected: SAL-006.sync. Static source/assertion mismatch; test not run.
- **R2-A03-D003 — partial sale-return retry has no stable request identity.** `returnSale` accepts no client idempotency key and constructs a fresh operation reference from current microseconds. Repeating an identical partial request while quantity remains is treated as a new return. The existing replay witness exercises only a full return. Affected: SAL-007.retry_idempotency.
- **R2-A03-D004 — sale creation has no request identity.** Replaying the same createSale intent mints another sale ID and posts another stock/journal effect; direct witness expects two invoices/effects. Affected: SAL-001.retry_idempotency.
- **R2-A03-D005 — initial sale payment is a second transaction.** Sale posting commits before createSale invokes settleSalePayment for the initial amount. If receipt posting fails, createSale reports failure although sale/stock/journal are durable. Affected: SAL-001.failure_atomicity and SAL-001.retry_idempotency.
- **R2-A03-D006 — failed hold save changes active cart before persistence.** `_holdCurrentCart` adds an in-memory held entry and empties the active cart before awaiting the held-list write; failure has no restore path. Affected: SAL-002.failure_atomicity.
- **R2-A03-D007 — clear-cart save failure is hidden after visible clear.** Clear updates UI then queues active-draft persistence with an error handler that only logs. A failed write can leave old draft persisted and make it reappear after restart. Affected: SAL-004.failure_atomicity.
- **R2-A03-D008 — quotation create replay creates a second document.** `createSaleQuotation` has no request identity or existing-intent lookup; replaying identical input creates a new ID, quotation number, header and line. The direct replay witness confirms two persisted quote documents. Affected: QUO-001.retry_idempotency.

## Review limits and inconclusive cases

R1’s 460 inconclusive rows were not carried forward as semantic conclusions. All 460 assigned requirement axes now have an individual R2 evidence row; 28 remain explicitly inconclusive where the available source and witness do not establish the complete requested boundary. These are not counted as valid. In particular, a few witnesses do not inspect remote cross-module completion, same-intent retry semantics, or required concurrency behavior. See each row’s scope note for the specific limit. No assigned IDs remain unreviewed.

## Repository/checkpoint state

- Branch: `audit/t02/parallel-r1-a03`.
- R2 review tree began from R1 branch HEAD `109d3351ea7c11e5ce7ed24bdfc535b50007148a` (short `109d335`), whose audit baseline names preparation commit `3c35b69e9b701540b6454530f9715f19e36290f5`; central gate SHA above.
- This is the final R2 review report. Review duration was approximately 51 minutes from the observed continuation at 17:00 UTC through 17:51 UTC; the start time is approximate.
- All reviewed evidence rows are `NOT_RUN`; no command executed tests, analysis, build, app, or actions.
- No non-owned rows or out-of-scope source changes are present. R1 results are preserved.
