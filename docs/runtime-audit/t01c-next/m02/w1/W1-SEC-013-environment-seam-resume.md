# M02-W1 SEC-013 retry environment seam

**Requirement:** `SEC-013.retry_idempotency`  
**Current disposition:** `MISSING / ENVIRONMENT`  
**Execution:** `NOT_RUN`

## Concrete seam

The indexed path is online store registration from `lib/features/security/login_gate_page_methods_02.dart:186-238`, through `lib/core/services/account_auth_service.dart:395-413`, followed by local owner provisioning in `lib/data/app_store_access_auth.dart:298-421`. The existing candidate at `test/runtime_audit_t01c_m02_w1_registration_retry_idempotency_test.dart:15-112` uses a `MockClient`. It can inspect submitted bodies and local SQLite/cache effects, but the mock returns one fixed successful remote account result and exposes no remote account ledger. Thus the candidate cannot observe whether the real service deduplicates registration or creates multiple remote accounts.

The code path has no caller-provided request identity, idempotency key, or request ID in its current API signature, body, or headers. An actual remote replay contract is not inferable from the local owner count.

## Safe isolated future approach

Only after the owner defines the retry identity and expected server behavior, run the registration flow against a nonproduction control-plane deployment with a disposable tenant and unique test identity. Submit one intent twice with the same stable identity, then inspect the service's authoritative account/registration record and response identity, as well as the local SQLite owner, identity settings, account cache, sync/outbox, and a fresh AppStore reload. Clean up the isolated tenant and remote account using the service's supported administrative fixture. Keep separate controls for two intentional registrations with distinct identities but equal business fields.

## Missing prerequisites

- Owner-approved definition of which retry requests share an identity and what result a replay returns.
- A nonproduction registration endpoint and disposable tenant/database with no production data.
- A supported way to submit or observe the stable request identity at the server boundary.
- A read-only, authoritative observation of remote account cardinality and returned identity, plus supported cleanup/reset.
- Permission to execute against that isolated service in a future phase.

Until those prerequisites exist, no remote test can establish the required behavior safely or deterministically. Preserve `MISSING / ENVIRONMENT`; the current candidate remains unexecuted and no local-only assertion should be treated as remote idempotency coverage.

**Existing evidence:** [SEC-013 retry review](SEC-013-retry-idempotency-review.json) and [SEC-013 delivery bundle](SEC-013-delivery.json). The central pinned row is in reconciliation `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
