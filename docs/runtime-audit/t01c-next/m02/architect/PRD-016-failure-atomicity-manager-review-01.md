# PRD-016.failure_atomicity — manager review 01

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT` suspected-source proposal; not an acceptance proposal.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger remains unchanged.

## Exact owner route and invariant conflict

`setProductPriceOverride` in `lib/data/app_store_pricing_costing.dart:520-559` replaces the in-memory override before awaiting its typed SQLite upsert and does not restore it if the await fails. The route does not record sync events or call a sync/outbox writer; the affected failure boundary is the cache/durable override projection.

W1 candidate revision `69ed8e0bf7d2638a4c35bee7d36bde1a7d5963ea`; file `test/runtime_audit_t01c_m02_w1_product_price_override_update_failure_atomicity_test.dart`; selector `AUD-T01C-M02-W1-PRD-016-FA-02 failed existing override update preserves old SQLite row while cache advances`; lines `12-100` (raw row checks `74-95`); SHA-256 `9e54ccc643d3cfb90fdff9f0f8636a1b84c0e7a395752c1d6a41e43d0a4c8545`.

The isolated candidate first persists an active LBP override at 900,000, then injects a SQLite abort for an attempted update to 1,800,000. Its unrun expected postimage compares cache at 1,800,000 to exactly one raw typed row retaining the original ID, 900,000 amount, active flag, and empty deletion marker. Source order supports a concrete cache/durable split hypothesis; it is not an observed runtime failure or a rollback witness.

## Scope and next action

Keep `PARTIAL / IMPLEMENTATION_DEFECT / NOT_RUN`. A future authorized consistency/recovery design or cache rollback change is needed before a closure witness can be proposed. This covers only updating an existing override under typed-row write failure. No production or central ledger changes were made.
