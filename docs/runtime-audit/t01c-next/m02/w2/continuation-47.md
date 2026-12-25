# M02-W2 continuation 47

**Prior head:** `3b1db041d32c96eb955441a80e76aa366cc4b652`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** candidate remains `NOT_RUN`; structural CSV/JSON validation and `git diff --check` only. No test, analyzer, build, or app execution.

## INV-031.restart W2 candidate

The transfer draft is page-local (`lib/features/inventory/warehouse_transfer_page.dart:21-32`) and a fresh page initializes with an empty cart (`:38-49`). The widget witness at `test/runtime_audit_w12_traceability_test.dart:632-678` adds and edits an unsubmitted draft, shuts down and disposes the current store, creates/initializes a fresh AppStore, and opens a fresh transfer page. It asserts no delete control, zero cart count/total, no durable transfer order and source stock still five. This witnesses the expected discard-on-restart boundary for the indexed draft action; it does not cover posted transfer restart persistence. Row remains PARTIAL / NOT_RUN pending independent review.
