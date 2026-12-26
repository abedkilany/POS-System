# SEC-012.concurrency environment and seam review — 2026-12-26

`SEC-012.concurrency` remains `MISSING / NOT_RUN`. This is a static environment assessment; no external account, service, test, app, analyzer, build, or Actions execution occurred.

## Concrete route and present evidence

The UI route is `lib/features/account/store_account_dashboard_page.dart:60-112`. Its `saving` flag disables duplicate submit only within this one dialog instance (`:65-76`); another instance/caller can still make an independent request. It calls `AccountAuthService.changePassword` (`:90-94`), which sends POST `/api/account/change-password` and returns only a decoded `AccountAuthResult` (`lib/core/services/account_auth_service.dart:487-509`).

The existing candidate `test/runtime_audit_t01c_m02_w3_owner_password_concurrency_test.dart:14-76` injects a `MockClient` barrier and demonstrates two direct service calls reach the mock transport before either response is released. It uses synthetic successful responses. It does not observe server credential state, the local owner credential, or concurrent UI state. The earlier candidate review `SEC-012-concurrency-candidate.md` correctly limits the evidence to transport overlap.

## Safe isolated approach

Use a dedicated disposable staging account and a service seam that sends both concurrent password changes to the real staging control plane with an intentionally synchronized barrier. Start from a known password, invoke both competing operations, then authenticate independently with the old and each proposed new password. Reopen the local SQLite store and independently read the owner credential hash/session state. Record both HTTP results and server audit/credential revision if the staging service exposes it. Do not use a production account or production endpoint.

This route is independently actionable only after the test environment and remote state oracle are available; the current mock candidate cannot establish the cross-boundary invariant.

## Missing prerequisites

- A disposable control-plane account and staging endpoint whose password state can be queried by a fresh authentication attempt.
- A service fixture or dependency injection seam for `store_account_dashboard_page.dart` to coordinate two separate UI callers, not just two direct API-service calls.
- An approved concurrency contract specifying whether two overlapping changes with the same old password and different new passwords may both succeed, which result is authoritative, and what local state is committed.
- A deterministic remote-state oracle or audit revision so the test can distinguish one accepted mutation from a race hidden by two mocked `ok: true` responses.

The selected Cloud runtime reports no configured secrets or outbound identity bindings; the available repository/network setup does not provide the staging account or service oracle. Without these prerequisites, retain the existing candidate as a transport-only observation and leave the key MISSING.
