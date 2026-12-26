# INV-011.failure_atomicity — manager review 01

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT` suspected-source proposal; not an acceptance proposal.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger remains unchanged.

## Exact owner route and invariant conflict

`reviewAutoCorrection` at `lib/data/app_store_inventory_count_reversal_batches.dart:248-278` updates the cached stock movement and records a review sync change before awaiting dirty persistence. There is no rollback around the await.

W1 candidate revision `67d5fecd7412c7322e6bcbdd2e74c31a3ddce915`; file `test/runtime_audit_t01c_m02_w1_auto_correction_review_failure_atomicity_test.dart`; selector `AUD-T01C-M02-W1-INV-011-FA-01 review write failure compares live and durable correction`; lines `14-101`; SHA-256 `6186223794d6ec34cd0758e7e1066f25c039b64785c94a3aa49da6f2d218ed05`.

The isolated candidate seeds a durable automatic-correction movement, injects rejection of its `reviewed_at` update, and invokes the exact owner method. Its unrun assertions compare a reviewed cache plus in-memory review event against an unreviewed durable movement; direct reads require no durable `sync_events` or `pending_sync_changes` row for that movement. The source ordering supports a cache/durable/in-memory-sync split hypothesis. The test is not a successful atomicity witness and does not report an observed failure.

## Scope and next action

Keep `PARTIAL / IMPLEMENTATION_DEFECT / NOT_RUN`. Future authorized consistency/recovery behavior must align the cache and in-memory sync projection with failed durable review persistence, then a regression witness should assert the chosen invariant. No production or central ledger changes are made here.
