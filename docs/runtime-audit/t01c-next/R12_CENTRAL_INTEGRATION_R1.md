# R12 central integration R1

Base: be3b0869f4f786ca367d43db7a836edce70c3853 (consolidated review); source: 983d22d5ac90bc3a0efe24c735659f69a0702632 (A01 central review). Selective static integration only, NOT_RUN.

| Axis | Integrated scope |
|---|---|
| ACC-002.retry_idempotency | updateAccount only and focused sequential replay test; independent DB version/audit assertion |
| ACC-012.failure_atomicity | settleCheque transaction with audit and postcommit notification; injected failure + retry |
| ACC-013.failure_atomicity | bounceCheque transaction with audit and postcommit notification; injected failure + retry |
| CSH-001.reversal | funded shift compensation test at existing service boundary |
| EXP-009.reversal | linked opposite cash/journal compensation test at existing service boundary |

Unrelated A01 cash-location/payment-account field-based dedup and VAT change deliberately excluded; expenses source-only witness not imported. Two W2 test teardown callbacks removed because resetForTesting already owns/closes the database. No canonical status promotion; integration is distinct from acceptance and runtime PASS. No test/analyzer/build/app/Actions or PR/main merge. All remaining dispositions in R12_CENTRAL_REVIEW.csv remain open; follow-up commits on this branch will record exact deltas.
