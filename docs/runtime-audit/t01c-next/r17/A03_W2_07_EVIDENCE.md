# R17-A03-W2-07 — SEC-010.retry_idempotency

Execution: `NOT_RUN`.

The indexed support-reset UI is currently implemented by `_openSupportPasswordReset()` in `lib/features/security/login_gate_page_methods_02.dart` (the assignment's evidence URL names `login_gate_page_methods_01.dart`). It calls `AccountAuthService.confirmSupportPasswordReset()` with login name, reset code, and new password. That service method has no request-ID parameter, sends no idempotency header, and posts only those three fields to `/api/auth/password-reset`. The server handler `server_api/auth/password-reset.js` does not read a request identity; it selects an unused, unexpired grant, marks it used, updates the account password, and revokes active auth sessions. This is a one-time-code contract, not a stable replay contract.

Witness: `test/runtime_audit_t01c_r17_a03_w2_sec010_retry_request_identity_test.dart`; selector `R17-A03-W2 SEC-010 repeated support reset intent emits two requests without identity`. A controlled `MockClient` captures two identical service calls and checks both POSTs carry the same reset payload and no idempotency key. Its two successful replies are mock responses only: the test does not exercise the server, assert real account mutation cardinality, or claim the reset code can be replayed remotely. Execution: `NOT_RUN`.

D01 explicitly approves a stable request ID for `SEC-010.retry_idempotency`, but the existing app/server service contract has no such field or durable deduplication receipt. Adding a client-only ID would not make server retries idempotent. A production fix requires a coordinated request-identity and server-side deduplication/replay contract, including safe treatment of the single-use reset grant and returned result. No such identity was added here.
