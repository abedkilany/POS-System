# INV-009.failure_atomicity — Priority A witness proposal

## Disposition proposal

- **Requirement/owner/lane:** `INV-009.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Proposed manager disposition:** `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`, for rollback behavior of an expiry batch adjustment when its journal insert aborts.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, or Actions command was run.

## Owner transaction and expected postimage

At production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `adjustExpiryBatchStock` in `lib/data/app_store_inventory_count_reversal_batches.dart:366-545` constructs the inventory-loss movement, then runs unified batch balance adjustment, waste-journal creation, movement recording, and balance assertion inside one `db.transaction` (`:416-532`). AppStore movement mirroring, product-cache refresh, cost-layer refresh, and `_recordSyncChange` occur after that transaction (`:533-545`).

The candidate seeds five units into a new tracked batch, installs a connection-local abort trigger for the distinct `inventory_waste` journal reference, and asks the route to dispose one unit. The required postimage is the exact preimage: batch quantity and SQLite total stock remain 5; no loss movement or waste journal exists; no matching AppStore movement is present; neither pending queue rows nor `sync_events` contain a matching `stock_movement`/`adjust_batch` record.

## Isolated witness

- **Test revision:** `2e8b935178effa03c91a05fda35e038b10e6d7c2`
- **File:** `test/runtime_audit_w11_stock_expiry_test.dart`
- **Selector:** `AUD-T01C-M02-W3-INV-009-FA-01 failed expiry journal insert rolls batch effects back`
- **Relevant lines:** `1408-1556`
- **Full-file SHA-256:** `4d3ad1fbde6e38d8339f30d5b62ef6c4d715e17d9b5f48a56265af9e060ba84f`
- **Fixture:** isolated Phase 5 SQLite store, unique product/warehouse, and a source adjustment that creates a uniquely referenced batch at quantity 5.
- **Failure seam:** temporary `BEFORE INSERT ON journal_entries` trigger aborting only the route's `inventory_waste` journal with reference number `W3-INV009-FA`.
- **Direct checks:** typed batch balance, independent SQLite total stock, loss movement rows, waste journal rows, typed pending queue, sync event rows, and the in-memory movement projection.

## Scope and limits

This is an eligible static proposal for the journal-insert failure path because the owner source places all transaction writes before the transaction boundary and all in-memory/outbox effects after it. It has not been executed, so this proposal does not claim a behavioral pass. It does not cover failures during the batch adjustment itself, movement insertion, or concurrent calls. Central status remains unchanged pending manager/architect review and the required later execution gate.
