# R17-A03-W2-11 — SEC-013.retry_idempotency

Execution: `NOT_RUN`.

Client source: `AccountAuthService.register()` posts username, password, full name, store name, and trial days to `/api/auth/register`. It has no stable request-ID argument, no idempotency header, and no persisted registration-intent identity. LoginGate calls it again if setup is retried; the later local owner provisioning/cache writes are also not keyed to an intent receipt.

Server source: `server_api/auth/register.js` creates random account/store/branch/subscription IDs and a session, then inserts the account, store, and subscription in separate statements. It has no idempotency receipt or request-ID lookup. A complete first registration followed by the same payload reaches the existing-store/username checks and returns `409`; the handler does not replay the original success/result. Because the writes are not one transaction, a failure between statements can also leave partial remote state before a later request is made.

Required coordinated D01 contract: the client must generate one stable ID for a registration intent, retain it across retry, and use a new ID for a distinct intentional registration. The server needs a durable request-ID plus payload fingerprint receipt, atomically coupled to account/store/subscription creation, that returns the same effective created account/store result on a replay and rejects a different payload using the same ID. Session recovery/token rotation semantics must be defined so the replay returns a usable session without creating another account/store or storing plaintext credentials in an unsafe receipt. Local owner provisioning must then consume that same receipt/identity and remain recoverable after remote success/local failure.

Blocker: current app/server contracts expose no request identity or receipt, and a mocked client response cannot establish remote deduplication, partial server state, or local owner convergence. No remote registration was called or replayed. No source edit or test was made for this key.
