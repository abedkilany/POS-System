# M03 W1 production round 49 — SYS-005 recovery identity failure split

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: `SYS-005.failure_atomicity` remains `PARTIAL / IMPLEMENTATION_DEFECT`; it is a source-backed suspected memory/durable state split, not a runtime failure claim.

## Source trace and invariant

`DirectControlPlaneService.recoverExistingStoreFromDirect` saves the previous runtime identity at `direct_control_plane_service_methods_02.dart:312`, accepts a remote recovery claim at lines 334-365, then calls `store.runtime.recoverExistingStoreIdentity` at lines 386-396 before downloading/applying the snapshot. A thrown exception is caught at lines 459-463; catch calls `_restorePreviousSyncMode` only. `_restorePreviousSyncMode` at `direct_control_plane_service_methods_01.dart:204-223` restores fields from the current identity and changes only `syncMode` to the previous value.

`recoverExistingStoreIdentity` builds the candidate at `app_store_identity_users.dart:112-132`, assigns `_appIdentity = recoveredIdentity` at line 133, and only then persists JSON at lines 134-137. If that SQLite settings write aborts, the runtime getter has the recovered Store/device token while `app_identity_v1` remains at its durable preimage. The invariant for this boundary is that a failed local identity commit must leave runtime and SQLite identity at the same pre-attempt value; external claim success does not justify publishing an uncommitted local identity.

Existing unrun witness: `test/runtime_audit_t01c_m03_w1_direct_recovery_identity_failure_atomicity_test.dart`, selector `failed recovery identity write leaves memory and SQLite divergent`. It injects an abort on `app_identity_v1`, drives the actual Direct recovery service with a successful claim response, and compares both identity observations after failure. It asserts the current split rather than whole-operation atomicity. Its SHA-256 is `f2a571e4457d3f9cd7d936b54c27c69337b8a1de263bae7bace9ed3559bf9b7b`.

Source SHA-256: `4390e868cae5f5b3054af462459d443a599ab30b208a13c61cbbb9caf3d7cc09` (`direct_control_plane_service_methods_02.dart`), `96942eb84a2a4af792f2ee2ff30132217dd5c1bbcdd81c2cdfb9d3312cd6aa02` (`app_store_identity_users.dart`), and source for mode restoration in `direct_control_plane_service_methods_01.dart`.

## Proposed remediation and focused future witness

No code edit is authorized here. Minimal production fix candidate: stage and validate the recovered identity, persist the serialized candidate first, then publish `_appIdentity` and notify listeners only after the write succeeds. Keep the remote claim and later snapshot/relay phases distinct; they need their own recovery contract.

For the future fix phase, use the existing service-level SQLite abort seam and actual recovery claim route. Assert the returned failure, one claim request, runtime identity equal to the preimage, and an independent SQLite read of the exact `app_identity_v1` preimage; also assert no snapshot request follows the failed identity commit. This would establish the bounded local commit invariant without claiming rollback of the remote claim. Current evidence remains static and `NOT_RUN`.
