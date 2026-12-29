# W1-06 patch request — BAR-003 failure atomicity

**Status:** `PARTIAL / NOT_RUN` pending the catalog owner’s batch API review.

The barcode page currently calls `catalog.addOrUpdateProduct` once per product in `_generateMissing` (`lib/features/barcode/barcode_labels_page.dart`). The product writer persists each product and its sync event/outbox in its own transaction. A failure on a later row can therefore leave earlier generated barcodes committed. The existing R12 witness injects a trigger failure on the second update and identifies the cache, SQLite, and outbox boundary.

## Requested API and behavior

Add `CatalogDomainPort.addOrUpdateProductsAtomically(Iterable<Product> products)` and implement it in the catalog domain owner. Use it for the selected missing-barcode batch.

For SQLite-authoritative storage, the batch operation must:

1. Validate and prepare every product before publishing any in-memory changes.
2. Write every product row, each corresponding sync event and pending outbox row, and the sync sequence in one outer SQLite transaction. A late injected row failure must roll all of them back.
3. Publish product/cache/index/derived-cache and in-memory sync/outbox changes only after the transaction commits. If the implementation has nested writers that publish before the outer commit, reload authoritative state after rollback before returning the error; do not leave first-row cache or sync state visible.
4. Preserve existing product permission checks and product normalization. A successful batch creates one update event per changed product. A retry after rollback must remain safe; a retry after a committed batch must find no remaining blank barcodes and add no duplicate events.

The UI should only rebuild/report completion after the batch method returns. Keep the per-product method’s behavior unchanged for unrelated callers.

## Witness

`test/runtime_audit_r17_a02_barcode_concurrency_test.dart`, selector `failed later barcode generation leaves product and outbox preimages intact`: inserts two products with blank barcodes, injects a SQLite `BEFORE INSERT` trigger failure on the second product upsert when the new barcode is non-empty, and independently compares cache, SQLite product rows, sync events and pending queue against their pre-batch values. The asserted trigger error proves the indexed upsert reached the injection point. Execution remains `NOT_RUN`.

This request does not change the central ledger. The witness encodes the atomic postcondition for the catalog owner’s implementation review.
