# PRD-012.failure_atomicity — Priority A witness candidate

## Current disposition

- **Owner/lane:** M02 / M02-W3
- **Central source:** `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Current central row:** `PARTIAL / UNRESOLVED`
- **Proposed manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT` pending review; this is a source-backed defect hypothesis, not a closure or acceptance proposal.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, or Actions command was run.

## Actual owner route and source evidence

The indexed route is `replaceAndDeleteCatalogItem(type: 'unit', ...)` at production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:379-456`. The owner replaces matching product values and records product update events at lines 413-432, then marks the old unit deleted and records its delete event at lines 436-447. It mutates those in-memory projections before awaiting `_saveDirty`.

`lib/data/app_store_persistence_sync_core_dirty_writes.dart:391-480` removes staged rows before awaiting persistence and starts products, units, and sync writes as separate futures under `Future.wait`. There is no transaction spanning the product row, unit tombstone, and outbox. The underlying typed-row upsert is `lib/core/storage/sqlite/business_sqlite_store_payload_batches.dart:3-40,215-233`; it runs a transaction for each entity key, not one transaction for the whole replacement. A product-row failure can therefore reject its transaction after the owner has already changed the cache, while unit/outbox writes are separate queued work.

## Added isolated witness

Test source: `test/runtime_audit_t01c_m02_w3_catalog_replace_failure_atomicity_test.dart` at W3 commit `c7cd2692010f264b460af309cde45c976b595637`.

- **Selector/lines:** `AUD-T01C-M02-W3-PRD-012-FA-01 unit replacement failure exposes split state`, lines 14-127.
- **Full-file SHA-256:** `6d37f56284781aab2a0d636037378713bdb963862a84f690939605f340ddf848`.
- **Fixture:** `support.readyPhase5SqliteStore()`; unique old/replacement unit and product IDs; direct read-only SQL against the fixture database.
- **Injected seam:** A temp `BEFORE INSERT ON products` trigger rejects the replacement product row with a deterministic error.
- **Independent assertions:** The candidate compares the in-memory product and old-unit state, the durable product row and catalog-unit tombstone, and the exact `pending_sync_changes` counts for product-update and unit-delete side effects.
- **Source-derived predicted split:** The candidate expects the cache and independent unit/outbox writes to reflect the replacement while the trigger-protected product row remains at its old unit. These are assertions in an unrun candidate, not observed results.

## Proposal and limits

Failure atomicity requires the replacement to leave one coherent product/unit/outbox postimage after a failure. The existing source stages the multiple state groups separately and clears staged dirty state before all writes finish. The candidate is designed to expose that split if the independently queued writes complete as source ordering suggests. It does not claim a passing behavioral result and is **not** eligible for `ACCEPTED_NOT_RUN`: the assertion outcome is unverified, and the candidate is intended to establish a suspected defect. If the central architect agrees with the invariant, classify the key as `PARTIAL / IMPLEMENTATION_DEFECT` and route the production fix to later authorized work.

No production code was edited. The central ledger was not modified.
