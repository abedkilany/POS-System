# INV-009.failure_atomicity — manager acceptance review 01

- Central row at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`: `PARTIAL / UNRESOLVED / NOT_RUN`.
- W3 proposal: `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`.
- Manager review: **eligible to submit to the central architect** as `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`, for the indexed expiry-batch stock-adjustment journal-insert failure path only.
- No test, analyzer, build, app, runtime or Actions execution occurred. This is a source-and-assertion review; the central ledger is unchanged.

## Evidence verified

- Owner implementation at `02b8cef554d2caf26b485b6813e366963d97ee49`: `adjustExpiryBatchStock` in `lib/data/app_store_inventory_count_reversal_batches.dart:366-545`. The batch balance, waste-journal insert, movement insert, and balance assertion occur inside the SQLite transaction at `:416-532`; AppStore movement projection, product/cost refresh, and sync recording occur after commit at `:533-545`.
- Isolated candidate revision `2e8b935178effa03c91a05fda35e038b10e6d7c2`; file `test/runtime_audit_w11_stock_expiry_test.dart`; selector `AUD-T01C-M02-W3-INV-009-FA-01 failed expiry journal insert rolls batch effects back`; lines `1408-1556`; full-file SHA-256 `4d3ad1fbde6e38d8339f30d5b62ef6c4d715e17d9b5f48a56265af9e060ba84f`.
- The fixture creates a uniquely identified batch with quantity 5 and injects an abort only for the route's `inventory_waste` journal reference. Independent postimage assertions check batch balance and total stock remain 5; zero loss movements; zero waste journal rows; zero matching pending-sync rows and sync events; and no in-memory loss movement.
- The witness calls the AppStore inventory owner route with the permission-bearing fixture. The failure seam is a real SQLite trigger inside the service transaction; the test does not mock the owner or durable observer.

## Scope and handoff

The assertions cover the relevant transaction and all affected durable/in-memory/outbox postimages for this injected journal-insert failure. The source places state projection and sync recording after transaction success, so the exact expected preimage is supported by static dataflow. The candidate is not executed and is not represented as an observed pass. It does not cover other transaction failure stages, concurrency, or retry semantics. Submit this exact `INV-009.failure_atomicity` proposal for independent central review; no central ledger changes are made here.

