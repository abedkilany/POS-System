# INV-012.concurrency — manager review 01

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT` suspected-source proposal; not an acceptance proposal.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger remains unchanged.

## Exact owner route and invariant conflict

The indexed operation is `createInventoryCountSession` in `lib/data/app_store_inventory.dart:22-63`. It checks for an active session before awaiting per-product SQLite stock snapshot reads. It adds and persists the session only after those awaits, and has no in-flight reservation spanning the check and publication. The sequential companion test expects a second call to throw and preserve one open session.

W1 strengthened candidate revision `718ef46a99a6382eff2e10f57860cf953bb211c4`, file `test/runtime_audit_t01c_m02_w1_inventory_count_concurrent_create_test.dart`, selector `AUD-T01C-M02-W1-INV-012-C-01 overlapping count creates expose session cardinality`, lines `12-132`, SHA-256 `eafc8b0d8849ec48e4b3486c54ffb864a9a41c33e7cc2e0caa2ba41c5bfea9de`.

The unrun candidate overlaps two calls with `Future.wait`, compares returned/in-memory/durable session IDs and open-session cardinality, independently validates each durable child line against warehouse inventory, and checks pending-sync and sync-event counts. Source order predicts both calls can pass the initial guard before either publishes. This conflicts with the supported sequential one-open-session invariant. The candidate is not evidence concurrency safety passed; it is a concrete defect hypothesis.

## Scope and next action

Retain `PARTIAL / IMPLEMENTATION_DEFECT / NOT_RUN`. A future authorized fix needs an atomic in-flight reservation or equivalent serialization around the guard, stock snapshot, and publication; a regression witness must then prove overlapping calls leave exactly one open session and a coherent durable snapshot. No production change or central ledger edit is made here.
