# SEC-007.retry_idempotency candidate

Added a NOT_RUN behavioral candidate that submits the same role creation request twice through `addOrUpdateRole`, with owner authorization before each call. It checks the resulting in-memory and SQLite role remain one role with the requested permissions, then directly queries pending sync rows and expects one `create` followed by one `update`, both carrying the exact same role identity, name, and permission set.

This records local state convergence alongside the duplicate sync effect. The implementation generates a new save timestamp and sync change for each call, and the public method accepts no replay/request identity. The candidate does not claim idempotent replay or cross-device handling; retain the row open pending a replay contract and independent review. No tests, analyzer, build, application, or Actions were run.

Source: `lib/data/app_store_identity_users_authentication.dart:392-449`; test: `test/runtime_audit_t01c_m02_w3_role_replay_test.dart`.
