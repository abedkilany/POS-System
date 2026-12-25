# SEC-012.concurrency candidate

Added an unrun overlapping-call candidate around `AccountAuthService.changePassword`. A held MockClient response barrier ensures both identical POST requests reach the transport before either response is released. It records the two matching request bodies and the synthetic responses.

This proves only that separate client invocations are not serialized by the API service. It does not model remote password state, determine whether both requests can succeed at the server, or observe local owner credential/cache writes because the service method returns only `AccountAuthResult`. Keep MISSING / NOT_RUN pending a concurrency contract and server/local owner outcome. No tests or runtime actions were run.

References: `lib/core/services/account_auth_service.dart:487-509`; `lib/features/account/store_account_dashboard_page.dart:60-111`; `test/runtime_audit_t01c_m02_w3_owner_password_concurrency_test.dart`.
