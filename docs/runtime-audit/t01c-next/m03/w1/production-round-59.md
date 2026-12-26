# M03 W1 production round 59 — SYS-005 successful recovery replay gap

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: `SYS-005.retry_idempotency` remains `PARTIAL / UNRESOLVED`; the existing denied-replay witness does not cover the successful claim boundary.

## Route and existing witness

The client sends the same store/branch/recovery-key/device identity to `/api/sync/recovery/claim` on each `recoverExistingStoreFromDirect` call (`direct_control_plane_service_methods_02.dart:305-352`). After an accepted claim, it writes recovered identity and Direct settings, obtains and applies a snapshot, and announces/heartbeats the Host (`:360-458`). The current `test/runtime_audit_t01c_m03_w1_direct_recovery_retry_test.dart`, selector `replaying a denied Direct recovery claim has no local side effects`, lines 13-58, replays only HTTP 409. It proves identical request body and unchanged local preimage on denial, not successful recovery replay. Its SHA-256 is `16e7b9518e8a9fa8d816dd2d278f61a63a2b357e23baa998898b2ac5c6247f7a`.

The repository’s server route `server_api/sync/recovery/claim.js:101-145` generates a fresh random device token for every accepted call and upserts the row for the supplied device ID. The request has no idempotency key (`direct_control_plane_service_methods_02.dart:334-352`). Thus the local adapter replay model and remote token/state effects are not settled by the current denied replay test. The existing one-success recovery witness, `test/runtime_audit_t01c_m03_w1_direct_recovery_snapshot_cross_module_test.dart`, selector containing `recoverExistingStoreFromDirect`, independently reads restored products but invokes only one claim; SHA-256 `a8f44da743ccae849bb2fb8ff3edb927b3141a3cc8694916aa623b88d858eb5e`.

Source SHA-256 values: `4390e868cae5f5b3054af462459d443a599ab30b208a13c61cbbb9caf3d7cc09` (`direct_control_plane_service_methods_02.dart`) and `4c2912fda60ecb7b70a22753bd08817866abe6eaf2ffe051d0416b51bb846abd` (`server_api/sync/recovery/claim.js`).

## Focused future witness

A supported success-replay contract needs the actual recovery UI/service route and server state. Use a controlled server/database fixture that accepts the first claim and records its device row/token, then repeats the same intent through a realistic retry after an uncertain client result. Independently assert the remote row/cardinality/token and local `app_identity_v1`, Direct settings, snapshot result, and relay effects. If repeated claims intentionally rotate tokens, document that accepted side effect; if a retry must be idempotent, bind it to stable intent identity. The current key stays partial pending this evidence. Execution remains `NOT_RUN`.
