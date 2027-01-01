# T02 Round 3 — A02 independent resolution

## Scope and authority

Reviewed the exact A02 assignment from `audit/t02/review-wave01` commit `6f3c8c051bda6009064dfb4dcb96a6621bf695bd`, including the complete R3 protocol and R2 central quality gate. The central files were read from that commit and were not merged or edited. Read the exact R2 rows for A02 at `f1144c9c186c16c19ed5510e8f0ec3b8cac879f6` and QUO-002 for A03 at `d77d0bfa384ed2c36d7231f9ce6846a6b096b2cb`. Static review is against the immutable production/test tree `3c35b69e9b701540b6454530f9715f19e36290f5`.

The branch started at the required R2 head `f1144c9c186c16c19ed5510e8f0ec3b8cac879f6`. Work was solo. No test, analyzer, build, application, or action was run. Every evidence row is `NOT_RUN`.

## Result

| R2 owner | Assigned | R3 valid | R3 defect | R3 inconclusive | Pending |
|---|---:|---:|---:|---:|---:|
| A02 | 17 | 11 | 0 | 6 | 0 |
| A03 / QUO-002 | 12 | 10 | 1 | 1 | 0 |
| **Total** | **29** | **21** | **1** | **7** | **0** |

All 29 assigned cases were reviewed. The evidence CSV contains 29 unique IDs, no foreign IDs, and only the two owners and R2 commits specified by the assignment. No finding is promoted to a runtime pass.

## R2 to R3 reconciliation

- A02 had 17 R2 inconclusive cases. The seven `PRD-009.*` rows now resolve as valid for the scoped shared category/unit replace/delete service: its current implementation and witnesses cover the documented category/unit contract, while brand replacement/deletion is separately unsupported and not claimed. `PRD-016`, `PRD-017`, `PRD-024`, and `PRD-026` also resolve as valid for their narrowly evidenced same-value/removal/quick-grid/extra-unit state outcomes. Six retry cases remain inconclusive: `BAR-004.retry_idempotency`, `INV-005.retry_idempotency`, `PRD-002.retry_idempotency`, `PRD-012.retry_idempotency`, `PRD-013.retry_idempotency`, and `PRD-027.retry_idempotency`. Their cited witnesses either exercise a different operation or do not bound exact replay side effects/acknowledgement semantics.
- A03's ten QUO-002 R2-valid cases were independently traced. Eight remain valid (`concurrency`, `cross_module`, `failure_atomicity`, `invalid_boundary`, `normal`, `permissions`, `physical_reads_writes`, `sync`). `QUO-002.calculation` is now a concrete production defect. `QUO-002.retry_idempotency` is inconclusive: a failed transaction can be retried to one conversion and same-store concurrent calls are bounded, but production has no request receipt and the successful lost-ack/replay response is not established by an “already converted” rejection.
- A03's two R2-inconclusive cases are resolved: `QUO-002.restart` has a fresh-store reopen witness for quote, invoice, stock, and convert-event payload; `QUO-002.reversal` has a conversion-specific sale-cancellation witness for retained link/status, restored stock, and reversed/posting journal family.

## Defect

`R3-A02-D001` affects `QUO-002.calculation` (production). The quotation form builds item prices from `defaultProductUsdPrice`, computes and stores raw item/discount totals, and lets the currency selector change only `invoiceCurrency`; quote detail/list labels that raw total using the selected currency. Conversion later converts the base-currency sale total to the selected invoice currency. Thus an LBP quote displays an unconverted USD/base amount as LBP, while its converted sale uses the FX-converted LBP amount. The USD-only conversion witnesses do not exercise this boundary. The evidence row cites the UI, quote persistence/model, conversion, and sale-calculation lines. No code was changed.

## Reconciliation and restrictions

- R1/R2 evidence and reports, the review register, assignment, Main, and central branch were not edited. Only the two permitted R3 A02 files were created/updated on this branch.
- No duplicate or out-of-scope requirement IDs; all evidence execution values are `NOT_RUN`.
- All commits for this work use `[skip ci]`; no force push or branch integration was performed.
- This is static evidence only. No central acceptance or T02/T03 closure is claimed.
