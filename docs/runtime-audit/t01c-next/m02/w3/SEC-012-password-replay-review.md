# SEC-012.retry_idempotency independent review

Reviewed W1 commit `3252317ba22b0184bdca776fe209e68e22ccf58a` statically. No tests or runtime actions were run; execution remains `NOT_RUN`.

`AccountAuthService.changePassword` posts the current/new password body with content type and bearer authorization. It has no replay/request identifier in the request. The candidate submits identical calls twice through `MockClient` and observes two identical bodies without the three inspected idempotency/request headers. Both mocked 200 responses are synthetic and say nothing about server replay behavior. The UI callback and local credential path are not exercised; the candidate does not establish one-time current-password behavior, durable server state, or local cache/owner-row effects.

Keep `SEC-012.retry_idempotency` `MISSING` / `NOT_RUN` pending an owner/server replay contract. This is narrow client-boundary evidence, not idempotency proof.

References: `lib/core/services/account_auth_service.dart:487-509`; `lib/features/account/store_account_dashboard_page.dart:90-116`; `lib/data/app_store_identity_users_credentials_persistence.dart:4-59`; test `test/runtime_audit_t01c_m02_w1_owner_password_change_replay_test.dart:12-66`.
