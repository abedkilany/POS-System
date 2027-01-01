# A03 — T02 Round 2 substantive review (checkpoint)

## Scope and method

Reviewed the assigned A03 cases against the production call paths, SQLite transaction boundaries, shared accounting/stock/payment/sync services, and the cited witness declarations and assertions. Central quality gate was read in full from `audit/t02/review-wave01` at `49ad3b46c20b659bcf357caa7e3c21192c3bab56` via fetch/show only; it was not merged. The evidence records static technical judgments only. No Tests, Analyzer, Build, app, Actions, or runtime execution were performed; every row is `NOT_RUN`. No production or test files, Main, or central register were changed. Existing R1 evidence/report remain intact.

Highest-risk reviewed paths so far are sale creation/edit/cancellation, return creation/cancellation/edit, sale cash refund, customer/supplier account payments, and startup inventory/document migrations; held-cart and clear-cart paths were also traced. Review followed permissions, authoritative state, stock/batch movements, journals, customer/supplier ledgers, cash, sync queues and exact witness assertions.

## Checkpoint counts

- Assigned: **460**; substantively reviewed and recorded: **360**; not yet reviewed in R2: **100**.
- REVIEWED_VALID_NOT_RUN: **325**.
- REVIEWED_DEFECT_NOT_RUN: **15**.
- REVIEWED_INCONCLUSIVE_NOT_RUN: **20**.
- Defect dispositions are not runtime failures: all remain NOT_RUN.
- Reviewed function groups: AUX-062, AUX-068, AUX-072, CUS-001, CUS-002, CUS-003, CUS-004, CUS-005, CUS-006, CUS-007, CUS-008, DLV-001, DLV-002, DLV-003, DLV-004, QUO-001, QUO-002, QUO-003, QUO-004, QUO-005, QUO-006, SAL-001, SAL-002, SAL-003, SAL-004, SAL-005, SAL-006, SAL-007, SAL-008, SAL-009, SAL-010, SAL-011, SAL-012, SAL-013, SAL-014, SUP-003, SUP-004, SUP-005. No non-A03 IDs.

## Defects found

- **R2-A03-D001 — outbox persistence is outside the business commit.** SQLite business effects commit before sale/return/cancel/edit mutations stage and persist sync records. The shared hot path clears dirty staging buffers before its independent async event/queue writes finish. A write error can return failure after durable business commit, leave an incomplete outbox, and make retry reject instead of reconstructing the missing event. Affected: SAL-001.failure_atomicity, SAL-001.retry_idempotency; SAL-005.failure_atomicity, SAL-005.retry_idempotency; SAL-006.failure_atomicity, SAL-006.retry_idempotency; SAL-007.failure_atomicity, SAL-007.retry_idempotency; SAL-008.failure_atomicity, SAL-008.retry_idempotency; SAL-010.failure_atomicity, SAL-010.retry_idempotency.
- **R2-A03-D002 — sale cancellation sync operation disagrees with its explicit witness.** SQLite-authoritative branch records `cancel`; serializer preserves it while host witness requires `sale_cancel`. Affected: SAL-006.sync. Static source/assertion mismatch; test not run.
- **R2-A03-D003 — partial sale-return retry has no stable request identity.** `returnSale` accepts no client idempotency key and constructs a fresh operation reference from current microseconds. Repeating an identical partial request while quantity remains is treated as a new return. The existing replay witness exercises only a full return. Affected: SAL-007.retry_idempotency.
- **R2-A03-D004 — sale creation has no request identity.** Replaying the same createSale intent mints another sale ID and posts another stock/journal effect; direct witness expects two invoices/effects. Affected: SAL-001.retry_idempotency.
- **R2-A03-D005 — initial sale payment is a second transaction.** Sale posting commits before createSale invokes settleSalePayment for the initial amount. If receipt posting fails, createSale reports failure although sale/stock/journal are durable. Affected: SAL-001.failure_atomicity and SAL-001.retry_idempotency.
- **R2-A03-D006 — failed hold save changes active cart before persistence.** `_holdCurrentCart` adds an in-memory held entry and empties the active cart before awaiting the held-list write; failure has no restore path. Affected: SAL-002.failure_atomicity.
- **R2-A03-D007 — clear-cart save failure is hidden after visible clear.** Clear updates UI then queues active-draft persistence with an error handler that only logs. A failed write can leave old draft persisted and make it reappear after restart. Affected: SAL-004.failure_atomicity.
- **R2-A03-D008 — quotation create replay creates a second document.** `createSaleQuotation` has no request identity or existing-intent lookup; replaying identical input creates a new ID, quotation number, header and line. The direct replay witness confirms two persisted quote documents. Affected: QUO-001.retry_idempotency.

## Review limits and remaining work

R1’s 460 inconclusive rows were not carried forward as semantic conclusions. R2 currently contains only the requirements listed in the evidence CSV. The remainder below is still unreviewed/PENDING for R2; no blanket acceptance is implied. Some reviewed axes also remain inconclusive where the witness does not inspect the required durable surface (notably restart/physical state or concurrency).

### Unreviewed assigned requirement IDs

`AUX-030.concurrency`, `AUX-030.cross_module`, `AUX-030.failure_atomicity`, `AUX-030.invalid_boundary`, `AUX-030.normal`, `AUX-030.permissions`, `AUX-030.physical_reads_writes`, `AUX-030.restart`, `AUX-030.retry_idempotency`, `AUX-076.concurrency`, `AUX-076.cross_module`, `AUX-076.failure_atomicity`, `AUX-076.invalid_boundary`, `AUX-076.normal`, `AUX-076.permissions`, `AUX-076.physical_reads_writes`, `AUX-076.restart`, `AUX-076.retry_idempotency`, `AUX-076.sync`, `AUX-078.concurrency`, `AUX-078.cross_module`, `AUX-078.failure_atomicity`, `AUX-078.invalid_boundary`, `AUX-078.normal`, `AUX-078.permissions`, `AUX-078.physical_reads_writes`, `AUX-078.restart`, `AUX-078.retry_idempotency`, `AUX-078.sync`, `SAL-015.calculation`, `SAL-015.cross_module`, `SAL-015.invalid_boundary`, `SAL-015.normal`, `SAL-015.permissions`, `SAL-015.physical_reads_writes`, `SAL-015.restart`, `SAL-016.calculation`, `SAL-016.cross_module`, `SAL-016.invalid_boundary`, `SAL-016.normal`, `SAL-016.permissions`, `SAL-016.physical_reads_writes`, `SAL-016.restart`, `SAL-017.calculation`, `SAL-017.invalid_boundary`, `SAL-017.normal`, `SAL-017.permissions`, `SAL-017.physical_reads_writes`, `SAL-017.restart`, `SAL-018.concurrency`, `SAL-018.failure_atomicity`, `SAL-018.invalid_boundary`, `SAL-018.normal`, `SAL-018.permissions`, `SAL-018.physical_reads_writes`, `SAL-018.restart`, `SAL-018.retry_idempotency`, `SAL-019.calculation`, `SAL-019.concurrency`, `SAL-019.cross_module`, `SAL-019.invalid_boundary`, `SAL-019.normal`, `SAL-019.permissions`, `SAL-019.physical_reads_writes`, `SAL-019.restart`, `SAL-019.retry_idempotency`, `SAL-020.calculation`, `SAL-020.cross_module`, `SAL-020.invalid_boundary`, `SAL-020.normal`, `SAL-020.permissions`, `SAL-020.physical_reads_writes`, `SUP-001.concurrency`, `SUP-001.cross_module`, `SUP-001.failure_atomicity`, `SUP-001.invalid_boundary`, `SUP-001.normal`, `SUP-001.permissions`, `SUP-001.physical_reads_writes`, `SUP-001.restart`, `SUP-001.retry_idempotency`, `SUP-001.sync`, `SUP-002.concurrency`, `SUP-002.cross_module`, `SUP-002.failure_atomicity`, `SUP-002.invalid_boundary`, `SUP-002.normal`, `SUP-002.permissions`, `SUP-002.physical_reads_writes`, `SUP-002.restart`, `SUP-002.retry_idempotency`, `SUP-002.sync`, `SUP-006.calculation`, `SUP-006.concurrency`, `SUP-006.cross_module`, `SUP-006.invalid_boundary`, `SUP-006.normal`, `SUP-006.permissions`, `SUP-006.physical_reads_writes`, `SUP-006.retry_idempotency`.

## Repository/checkpoint state

- Branch: `audit/t02/parallel-r1-a03`.
- R2 review tree began from R1 branch HEAD `4654f0d1c8c187ef98cda576106ce1cbf7697107` (short `4654f0d`), whose audit baseline names preparation commit `3c35b69e9b701540b6454530f9715f19e36290f5`; central gate SHA above.
- This report is a progress checkpoint, not completion of the 460-case assignment. Review duration at this checkpoint is approximately 42 minutes from the observed R2 continuation at 17:00 UTC through 17:42 UTC; wall-clock start is approximate.
- All reviewed evidence rows are `NOT_RUN`; no command executed tests, analysis, build, app, or actions.
- No non-owned rows or out-of-scope source changes are present. R1 results are preserved.
