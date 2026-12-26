# M01-W2 SAL-003 / SAL-016 permission bypass review — 2026-12-26

**Proposal only.** Both witnesses are authored but not executed. No acceptance is claimed. No production code or central ledger is changed.

## Pinned state and current dispositions

- Existing W2 branch head verified before authoring: `7d873f3bfcf1753af6224636f2b04dfd9832a28d`.
- Indexed source snapshot: `02b8cef554d2caf26b485b6813e366963d97ee49`. The four source file blobs cited below match that snapshot exactly in the W2 worktree.
- At central reconciliation `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, both rows are `PARTIAL / AXIS_NOT_INDEPENDENTLY_CERTIFIED`; both cite older W1 evidence and have no `accepted_case_keys`. W1 evidence shows visible controls disabled, not the alternate callback routes below.
- Proposed disposition for each row: `BLOCKED / IMPLEMENTATION_DEFECT`. This is a source-backed defect hypothesis. Execution remains `NOT_RUN` and central acceptance remains for independent review.

## SAL-003.permissions — held-cart restore

The visible Restore action is permission-gated at `lib/features/sales/sales_page_cart_panel.dart:249-257`, but the F5 shortcut at `lib/features/sales/sales_page_shortcuts_cart.dart:194-195` calls `_showHeldCartsDialog()` without checking `canSell`. Selecting the held cart calls `_restoreHeldCart`; `lib/features/sales/sales_page_held_carts_scanner.dart:154-206` transfers its items into the active cart and persists the held-cart list without the permission check. The alternate entry point bypasses the visible button gate.

Witness: `test/runtime_audit_t01c_m01_w2_held_cart_shortcut_permission_bypass_test.dart`, commit `2cb1cd3919537d29cbd463c82910109db4a202f5`, selector at line 20, full-file SHA-256 `07c5016fb203a2adaf059fb3fc1c5fad566a0ead7dc19c1cfdcaaea25983aed5`. The fixture stores a held cart under `sale_held_carts_v1`, mounts the owning `SalesPage` as a `salesView`-only user, confirms the Restore button has no callback (lines 94-101), sends F5, selects the held cart, and expects its quantity to appear in the active cart and the stored held-cart list to become `[]` (lines 103-125). The expected visible/durable effects are derived from the fixture and SQL assertions. Test was not run.

## SAL-016.permissions — draft quantity change

The quantity plus button at `lib/features/sales/sales_page_cart_panel.dart:83-92` always installs a callback. `lib/features/sales/sales_page_credit_notes_returns.dart:202-213` updates the draft cart without checking `canSell`. The route permits a view-only user to change an unposted draft.

Witness: `test/runtime_audit_t01c_m01_w2_sale_quantity_permission_bypass_test.dart`, commit `198a0362698cfc4c59fc3769bdd4e2c8f29e6032`, selector at line 17, full-file SHA-256 `115b101caf3dfa51343bea82ef641aead4e5af3c1df262d3438176423f110086`. The fixture creates a product and draft cart under a user with `salesCreate`, switches the mounted `SalesPage` session to `salesView` only, asserts the increase callback is non-null, taps it, and checks visible quantity `1 → 2` (lines 78-108). A separate SQLite query asserts zero posted rows in `sales` (lines 109-111). The exact expected visible and durable outcomes are derived from the test fixture; test was not run.

## Delivery limits

The W2 candidates supersede neither existing evidence nor the central ledger. They show source and witness gaps that make the current partial claims insufficient; they do not establish runtime results. A production fix or owner-authorized phase change is outside this review.
