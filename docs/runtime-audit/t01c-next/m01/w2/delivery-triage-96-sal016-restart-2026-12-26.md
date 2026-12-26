# M01-W2 SAL-016.restart triage proposal — 2026-12-26

**Proposed category: TEST_ONLY. Current status remains PARTIAL; execution is NOT_RUN. No acceptance is claimed.**

## Exact indexed operation and source

- Central indexed source: `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/features/sales/sales_page_shortcuts_cart.dart:126-143` / `lib/features/sales/sales_page_credit_notes_returns.dart:202-219`.
- The operator edits an unposted in-memory sale cart. Restart persistence must establish that the visible draft quantity does not become a posted sale or inventory movement, and that existing persisted inventory remains intact.

## Existing witness

- Test revision: `9f65f04fa7fedc9dc74be5c22ad8310a8d0fd8b9`.
- File: `test/runtime_audit_w01_sales_behavior_test.dart`.
- Full-file SHA-256: `a488ba7c2453bec31ddf6c3bb3d353f4ac73401fdb93ecf89c1fa4491c10c22d`.
- Selector: `AUD-T01C-W01-0045 unposted cart add and quantity change do not survive restart`, line 1897; test body lines 1897-1927.
- Fixture: `_openSalesFixture` at lines 28-53 creates a SQLite-backed Coffee product with stock 10. The actual `SalesPage` route adds the product and increases the draft quantity from 1 to 2 (lines 1903-1912).
- Reopen boundary: unmounts the page, shuts down the store, reopens the validated SQLite database, and initializes a fresh `AppStore` using `_reopenPersistedSalesStore` at lines 56-69 (test lines 1914-1918).
- Independently derived expected durable and visible outcomes: after remount, the unposted cart is empty, no quantity field is present, persisted inventory remains 10, the `sales` table remains empty, and the route reports no exception (test lines 1920-1927).

The central reconciled row is currently `PARTIAL / AXIS_NOT_INDEPENDENTLY_CERTIFIED`; its `accepted_case_keys` is empty. This is the existing witness already cited by that row, so this proposal reviews it without duplicating or replacing its evidence. Static review supports the more specific `TEST_ONLY` planning category; the witness has not been executed and does not support acceptance yet.
