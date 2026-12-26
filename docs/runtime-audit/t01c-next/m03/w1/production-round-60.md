# M03 W1 production round 60 — AUX-069 single-use Direct retry witness

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. The new test was not run; no analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Proposed disposition: `AUX-069.retry_idempotency` remains `MISSING / UNRESOLVED`; the new isolated candidate is not independently accepted.

## Current route and replay contract

`SyncSetupPage._connectDirect` claims the entered code, then applies the Host snapshot. On snapshot failure or exception it calls `rollbackProvisionalPairing` and restores local identity and Direct settings (`sync_setup_page_pairing.dart:170-235`). The Direct client submits the code without an idempotency key (`direct_control_plane_service_methods_02.dart:25-42`). The repository server's pairing claim updates `claimed_at` atomically and returns HTTP 409 on a second use (`server_api/sync/pairing/claim.js:90-100`). This defines the supported replay boundary: the same one-time code must be rejected after the first accepted claim; retrying with a newly issued code is a separate action.

## Added isolated candidate

Test revision: `d6393a9102c40855411917c4888b567f26b2b320`.

Test file: `test/runtime_audit_t01c_m03_w1_direct_pairing_single_use_retry_test.dart`, lines 18-231; selector `same used Direct code is rejected after post-claim rollback`; SHA-256 `de8536f6c54104b9f33615864202fdc17c34e90dcf5c3ac991a683b069e6ed84`.

The file-backed `M03Fixture` drives the actual `SyncSetupPage` route through a loopback claim and Direct snapshot relay. The first one-time claim succeeds; the fixture returns a snapshot manifest and then an injected failure, exercising the route's rollback. The user then retries with the same code; the controlled server returns the source-defined 409 single-use response. The test checks two claim requests, no further snapshot manifest, exact runtime and persisted identity preimages, and unchanged Direct settings preimage. Expected outcome is independently supported by the repository's server claim handler above, while the loopback transport isolates the UI route.

The candidate does not execute or inspect the server database; it models the server's documented single-use response. It does not prove a successful retry using a new code or close other rollback axes. Review this candidate before proposing any central status change.

Source SHA-256 values: `1c2cbbe1f598c61475f1a101dae32cf620a5ee894ca3049967169dba5eda56f0` (`sync_setup_page_pairing.dart`), `4390e868cae5f5b3054af462459d443a599ab30b208a13c61cbbb9caf3d7cc09` (`direct_control_plane_service_methods_02.dart`), and `e9f129e66c424edafeb343dcb9a0e1e5f64d6f018c1ed2047a709006fb3b0e8b` (`server_api/sync/pairing/claim.js`).
