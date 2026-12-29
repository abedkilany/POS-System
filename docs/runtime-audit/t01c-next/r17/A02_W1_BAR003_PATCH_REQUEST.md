# W1-06 patch request — BAR-003 failure atomicity

**Status:** `SOURCE_READY / NOT_RUN`; the focused witness and source batch path are authored, pending central verification.

The barcode page currently calls `catalog.addOrUpdateProduct` once per product in `_generateMissing` (`lib/features/barcode/barcode_labels_page.dart`). The product writer persists each product and its sync event/outbox in its own transaction. A failure on a later row can therefore leave earlier generated barcodes committed. The existing R12 witness injects a trigger failure on the second update and identifies the cache, SQLite, and outbox boundary.

## Requested API and behavior

`CatalogDomainPort.updateProductBarcodesAtomically(Map<String, String> barcodes)` is implemented and used for the selected missing-barcode batch. It is intentionally scoped to existing, active products whose barcode is blank.

For SQLite-authoritative storage, the batch operation must:

1. Validate and prepare every product before publishing any in-memory changes.
2. Write every product row, each corresponding sync event and pending outbox row, and the sync sequence in one outer SQLite transaction. A late injected row failure must roll all of them back.
3. Publish product/cache/index changes only after the transaction commits; the shared sync/outbox helper publishes in-memory sync state after its transaction commits. Do not leave first-row cache or sync state visible after rollback.
4. Preserve existing product permission checks and product normalization. A successful batch creates one update event per changed product. A retry after rollback must remain safe; a retry after a committed batch must find no remaining blank barcodes and add no duplicate events.

The UI should only rebuild/report completion after the batch method returns. Keep the per-product method’s behavior unchanged for unrelated callers.

For non-SQLite-authoritative adapters, the method preserves the existing sequential single-product fallback. The atomic batch guarantee is therefore scoped to SQLite-authoritative storage; the non-SQLite fallback remains a known limitation.

## Witness

`test/runtime_audit_r17_a02_barcode_concurrency_test.dart`, selector `failed later barcode generation leaves product and outbox preimages intact`: inserts two products with blank barcodes, injects a SQLite `BEFORE INSERT` trigger failure on the second product upsert when the new barcode is non-empty, and independently compares cache, SQLite product rows, sync events and pending queue against their pre-batch values. It drops the trigger, retries the same UI action, and asserts both barcodes commit with exactly one update event and queue row per product. The asserted trigger error proves the indexed upsert reached the injection point. Execution remains `NOT_RUN`.

This request does not change the central ledger. The witness encodes the atomic postcondition for the catalog owner’s implementation review.
