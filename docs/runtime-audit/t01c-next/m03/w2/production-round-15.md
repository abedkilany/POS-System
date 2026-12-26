# M03-W2 production round 15

The current architect ledger reassigns `AUX-009.permissions` to M03-W2. At selection, it is `MISSING`, with no accepted witness, worker claim, or existing candidate in the ledger. This batch is limited to the missing-credential route.

Candidate declaration: `test/runtime_audit_t01c_m03_w2_admin_subscriber_missing_token_permissions_test.dart` — `M03 subscriber page without an admin token sends no list request`. It mounts `AdminSubscribersPage` with no `AccountAuthCache`, observes the explicit sign-in error, asserts no list tile/subscriber row is displayed, and records zero HTTP requests. It covers only absence of admin/account credentials, not the permission policy for other authenticated roles.

This is a scoped permissions candidate, not a claim about all subscriber-management authorization. Execution remains `NOT_RUN`.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; runtime introspection is unavailable in this session.

No application code changed. No test, analyzer, build, app, or action was run.
