# INV-030.restart — Priority A static acceptance proposal

## Proposal

- **Requirement/owner/lane:** `INV-030.restart` / M02 / M02-W3
- **Current central ledger:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Proposed status/category:** `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, or Actions command was run.

This is an eligible static proposal for manager and central architect review. It covers only restart behavior of an unsubmitted transfer draft; it does not claim transfer creation or movement correctness.

## Source and contract

At production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `WarehouseTransferPage._cart` is an in-memory list initialized empty in `lib/features/inventory/warehouse_transfer_page.dart:21-32`. `_addProduct` at `:106-138` changes only that list and calls `setState`. The page submits a durable create only in `_submitTransfer` at `:211-247`, by calling `createWarehouseTransferOrder`. The owner route persists the order and transfer movements within a SQLite transaction in `lib/data/app_store_warehouse_cash.dart:160-245`, and queues its sync change later in that route. Thus a draft that was added and edited but never submitted should be absent after a fresh page/store, with no transfer-order, movement, or outbox side effect.

## Witness

- **Test revision:** `991129f89a38c1dca57fa571098dfdb1ee05b3c1`
- **File:** `test/runtime_audit_w12_traceability_test.dart`
- **Selector:** `AUD-T01C-W12-016 transfer draft add/remove stays local and permission gated`
- **Relevant lines:** `486-650` (the restart portion is `584-650`; the test continues with separate boundary assertions through line 680)
- **Full-file SHA-256:** `b991de2f87893e558dfba6b980a9075c90c36066c121ac6201f9b8f35ea5e468`
- **Fixture:** Isolated SQLite `support.readyPhase5SqliteStore()`, one tracked product, two warehouses, and a directly persisted source quantity of 5. The actual `WarehouseTransferPage` route is rendered with an authorized session, the product is added, and quantity 2 is entered. The test then shuts down the previous fixture and reopens the existing validated SQLite file through `SqliteMigrationManager.initializeFromExistingSqliteIfValidated()` before creating a fresh `AppStore`/page.
- **Independent expected values:** Before restart the page shows one draft line and base total 2. After restart the cart and total are zero; direct SQL must find zero active warehouse-transfer orders, zero `warehouse_transfer_order` pending-sync changes, zero `warehouse_transfer_order` sync events, and zero active `transfer_out`/`transfer_in` movements; an independent warehouse balance read must remain 5. The reopened durable side-effect assertions are at lines 630-650.

## Review basis and limitation

The test closes the original SQLite fixture, reopens the existing validated file through `SqliteMigrationManager.initializeFromExistingSqliteIfValidated()`, and only then checks the fresh AppStore/page and direct durable postimage. The direct assertions cover the transfer order, both queue layers (`pending_sync_changes` and `sync_events`), transfer movements, and unchanged source stock. The candidate uses no mock for the owner route or durable observer.

This proposal does not infer that drafts generally persist across application restarts. It certifies the indexed operation's local draft state is discarded cleanly before submission, across a validated durable-file close/reopen. Central status is unchanged until the architect reviews the proposal. The corrected file-reopen path was statically checked but not executed.
