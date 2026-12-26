# PRD-020.concurrency — manager review 01

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT` suspected-source proposal; not an acceptance proposal.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger remains unchanged.

## Exact owner route and invariant conflict

The indexed owner is `addOrUpdateSupplierProductPrice` in `lib/data/app_store_supplier_insights.dart:212-334`. It reads the current cached row as `previous`, but begins history from the incoming `price.priceHistory`; when that stale caller history omits a concurrent change, the second overlapping write can replace the first history transition while increasing version and recording another event.

W2 candidate revision `4128d0dbfe93c056cb6a90ef981af3efed6b8002`; file `test/runtime_audit_t01c_m02_w2_supplier_price_concurrency_test.dart`; selector `AUD-T01C-M02-W2-PRD-020-C-01 concurrent supplier cost edits expose stale history postimage`; lines `15-145`; SHA-256 `bad4984f037c23665a0e30e7a82acec368854ce6ad940b1124dc7faa03bd7b26`.

The unrun fixture overlaps two owner calls from the same cost-2 stale model. It checks cache and typed SQLite row end at cost 3.5/version 3 with only the 2.5→3.5 history item, while the two ordered update-event payloads each preserve their own transitions (2→2.5 and 2.5→3.5) and each has one pending-sync and one sync-queue row. This is a source-backed predicted loss in the current entity history, not a missing event or observed runtime outcome.

## Scope and next action

Retain `PARTIAL / IMPLEMENTATION_DEFECT / NOT_RUN`. Future remediation needs an authorized source change that merges from latest entity history or serializes/rejects stale concurrent updates; then the same fixture should verify the corrected durable history and events. No production or central ledger changes are made here.
