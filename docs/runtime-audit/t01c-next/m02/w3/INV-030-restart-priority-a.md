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

- **Test revision:** `d0a7e3d23c82890b2870be5c8f2bc74e0d1bdee9`
- **File:** `test/runtime_audit_w12_traceability_test.dart`
- **Selector:** `AUD-T01C-W12-016 transfer draft add/remove stays local and permission gated`
- **Relevant lines:** `485-632` (the restart portion also carries existing adjacent axis assertions through line 661)
- **Full-file SHA-256:** `cad4e913d59dd06026a7fcbf4e99c5d19dd15cdbd2cd23720cafa43305a10c9e`
- **Fixture:** Isolated SQLite `support.readyPhase5SqliteStore()`, one tracked product, two warehouses, and a directly persisted source quantity of 5. The actual `WarehouseTransferPage` route is rendered with an authorized session, the product is added, and quantity 2 is entered before unmount and a fresh `AppStore`/page is created.
- **Independent expected values:** Before restart the page shows one draft line and base total 2. After restart the cart and total are zero; direct SQL must find zero active warehouse-transfer orders, zero `warehouse_transfer_order` pending-sync changes, and zero active `transfer_out`/`transfer_in` movements; an independent warehouse balance read must remain 5. The newly added direct outbox and movement assertions are at lines 622-631.

## Review basis and limitation

The missing exact side-effect assertions are now present. The pre-existing test already checks the real UI draft-add route, fresh AppStore/page restart, empty draft projection, no transfer-order row, and unchanged source stock. Source inspection independently derives that unsubmitted `_cart` state is not a durable operation and that only submit reaches the order transaction. The candidate uses no mock for the owner route or durable observer.

This proposal does not infer that drafts generally persist across application restarts. It certifies the indexed operation's local draft state is discarded cleanly before submission. Central status is unchanged until the architect reviews the proposal.
