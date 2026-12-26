# PRD-001.failure_atomicity — Priority A failure witness

## Disposition proposal

- **Requirement/owner/lane:** `PRD-001.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Proposed manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT`, pending execution and review.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, or Actions command was run.

## Source route and expected failure postimage

At production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `addOrUpdateProduct` in `lib/data/app_store_catalog_parties_expenses.dart:78-223` adds a new product to `_products` and indexes it before recording its create change and awaiting `_saveDirty` (`:140-177`). The SQLite hot path in `lib/data/app_store_persistence_sync_core_dirty_writes.dart:364-475` starts typed product persistence and sync persistence as separate futures; `persistRows` removes the staged business rows before the upsert, and the outbox list is cleared before its write.

The candidate fails only the durable product INSERT with a temp trigger, after creating a zero-stock product. Its expected defect witness is a missing SQLite product row alongside a present in-memory product and a new matching create change in the in-memory sync projection, `pending_sync_changes`, and `sync_events`.

## Isolated witness

- **Test revision:** `453f5e417875c00e84b050ee81c62c692319e721`
- **File:** `test/runtime_audit_t01c_m02_w3_product_create_failure_test.dart`
- **Selector:** `AUD-T01C-M02-W3-PRD-001-FA-01 failed product insert exposes split state`
- **Relevant lines:** `11-97`
- **Full-file SHA-256:** `144cb89e4dbd139fcf064660147394c161fe74521c602e200b6c245f5378e1a3`
- **Fixture:** isolated Phase 5 SQLite store, a unique new zero-stock product, and product-create permission.
- **Failure seam:** temporary `BEFORE INSERT ON products` trigger matching the new product ID.
- **Independent checks:** durable product row count is zero, AppStore product cache contains the new ID, and before/after counts cover its create `pending_sync_changes`, `sync_events`, and in-memory `store.sync.changes` entry.

## Scope and limit

This is a suspected defect witness, not an `ACCEPTED_NOT_RUN` proposal. Its exact assertion outcome is unverified; static source ordering predicts the cache and sync postimage may diverge from the missing product row. It covers only product-row insert failure for a zero-stock create and does not claim atomicity for derived rows or opening-stock creation. Central status remains unchanged.
