# INV-030.restart — manager acceptance review 01

- Central row at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`: `PARTIAL / UNRESOLVED / NOT_RUN`.
- W3 worker proposal: `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`.
- Manager review: **eligible to submit to the central architect** as `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`, limited to the restart axis for an unsubmitted warehouse-transfer draft.
- No test, analyzer, build, app, runtime or Actions execution occurred. This is a static review of the test's route and assertions; the central ledger is unchanged.

## Evidence verified

- Production route at `02b8cef554d2caf26b485b6813e366963d97ee49`: `WarehouseTransferPage._addProduct` at `lib/features/inventory/warehouse_transfer_page.dart:106-138` changes the in-memory draft; `_submitTransfer` at `:211-247` is the separate durable operation.
- Actual UI witness revision `991129f89a38c1dca57fa571098dfdb1ee05b3c1`, file `test/runtime_audit_w12_traceability_test.dart`, selector `AUD-T01C-W12-016 transfer draft add/remove stays local and permission gated`, relevant lines `486-650`, full-file SHA-256 `b991de2f87893e558dfba6b980a9075c90c36066c121ac6201f9b8f35ea5e468`.
- The fixture adds one product to the actual WarehouseTransferPage draft and edits its quantity. It shuts down the fixture and reopens the existing validated SQLite file via `SqliteMigrationManager.initializeFromExistingSqliteIfValidated()` before creating a fresh AppStore and page (`test/runtime_audit_w12_traceability_test.dart:584-627`).
- Independent post-reopen assertions check empty cart and zero total; zero active `warehouse_transfer_orders`, `pending_sync_changes`, and `sync_events` for `warehouse_transfer_order`; zero active transfer-out/in movements; and unchanged source warehouse balance 5 (`:628-650`). The same fixture had quantity 2 in the unsubmitted draft before shutdown (`:577-582`).

## Scope and handoff

The source contract is that adding a product changes only `_cart` until submit. The test verifies that this draft does not reappear after a durable-file reopen and produces no transfer order, movement, or sync side effect. This supports only `INV-030.restart`; it makes no claim for transfer creation, successful movement, reversal, or other adjacent axes. The candidate is not run and is not reported as observed behavior. Submit this exact key and witness for independent central review; do not modify the central ledger.

