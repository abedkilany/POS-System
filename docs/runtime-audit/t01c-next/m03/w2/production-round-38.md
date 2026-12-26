# M03-W2 production round 38 — AUX-022 restart prerequisite

- Requested worker model/reasoning: `gpt-6-luna / high`; runtime introspection unverified.
- Current central row: `AUX-022.restart`, M03-W2, `PARTIAL / TEST_ONLY`, reason `ADMIN_DELETE_STATE_SURVIVES_PAGE_REMOUNT_ONLY`, from `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Proposed disposition: retain `PARTIAL / TEST_ONLY`; no status/category change proposed. Execution remains `NOT_RUN`.

## Existing witness and limitation

- Indexed app route: `02b8cef554d2caf26b485b6813e366963d97ee49:lib/features/admin/admin_subscribers_page_split_01.dart:400-425`.
- Existing UI witness: `a6be578c6844cec1bc2c482be5b8d6b610333f14:test/runtime_audit_t01c_m03_w2_admin_subscriber_delete_restart_test.dart:30-109`, selector `M03 confirmed subscriber deletion remains absent after page remount`, full-file SHA-256 `5bf4ebc5a359b6582801447a5b49a5520c24d169cf8e3dc1b6876dabbe07551f`.
- Fixture: fresh `AdminSubscribersPage` widget instances and `http.MockClient`; the shared mock closure stores `subscriberPresent` as a process-local boolean. It verifies one DELETE and three GETs, but the second page reads the same in-memory mock variable. A file-backed `M03Fixture` would not make that remote mock state durable or independent.
- Actual receiver: `02b8cef554d2caf26b485b6813e366963d97ee49:server_api/admin/subscribers.js:181-222`. The handler deletes dependent rows and then `app_accounts` through PostgreSQL `sql` calls. The current Dart witness does not invoke this owner route or read that durable receiver state.

## Required prerequisite

A narrow witness must drive the actual admin subscribers handler against a disposable PostgreSQL database, issue DELETE, recreate the app/client service/page session, then perform a fresh GET or independent database read and verify the account remains absent. No disposable PostgreSQL test service or safe test database connection is configured in this workspace. Existing query-stub tests call the handler but do not provide durable receiver state across a fresh process; adding another in-memory mock or a file-backed client store would not meet the receiver obligation. Do not use production data. No runtime test was executed.

No additional candidate was added for this key. Keep it visibly PARTIAL until the isolated receiver prerequisite is available or the owner approves a narrower restart contract.
