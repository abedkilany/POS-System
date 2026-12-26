# M03 W1 production round 50 — SYS-013 LAN pairing commit boundary

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: `SYS-013.failure_atomicity` remains `PARTIAL / IMPLEMENTATION_DEFECT`; the finding is a source-backed memory/durable split hypothesis, not an executed failure.

## Source trace and invariant

The actual LAN pairing path `claimPairingCode` accepts and validates the Host claim (`lan_sync_service_io_methods_02.dart:487-544`), builds the Client identity (`:546-553`), and delegates to `updateIdentityDuringSetup` (`:554`). The local setup writer normalizes and validates the candidate, assigns `_appIdentity` first, and then writes `app_identity_v1` (`app_store_identity_users.dart:333-347`). On an injected SQLite abort, `claimPairingCode` catches and returns a failed `LanSyncResult` (`lan_sync_service_io_methods_02.dart:607-609`) without restoring the prior runtime identity. The expected invariant at this boundary is that a rejected durable identity write leaves runtime and stored identity at the same pre-pairing values; no snapshot request should follow.

Existing unrun witness: `test/runtime_audit_t01c_m03_w1_lan_pairing_identity_failure_test.dart`, selector `LAN pairing identity write failure stops before snapshot requests`, lines 14-65. It injects a SQLite abort for `app_identity_v1`, serves an accepted loopback pairing claim, and asserts failure, only the claim request, runtime token changed, and durable raw identity unchanged. This supports a scoped observed split; it does not claim the full multi-stage pairing workflow is atomic. SHA-256: `e8b1bc516da31c194d2dbdb78102e6a58959751092b44110bb5dccafe127d3a5`.

Source SHA-256 values: `4eeeb0268a4f8c12343190581bc79cb91f6cf21f95bf86001b1b16caaec3c61c` (`lan_sync_service_io_methods_02.dart`) and `96942eb84a2a4af792f2ee2ff30132217dd5c1bbcdd81c2cdfb9d3312cd6aa02` (`app_store_identity_users.dart`). The setup interface forwards into this implementation at `app_store_domains_runtime.dart:68-70`.

## Proposed remediation and focused future witness

No source change is authorized in T01c. Minimal future fix candidate: serialize/persist the normalized candidate before publishing it as runtime identity, and only publish/notify after durable success. Keep subsequent snapshot import and LAN settings writes as separate stages with explicit compensation/recovery semantics.

The existing failure-injection witness can be adapted after the implementation phase to assert the failed result, preimage equality in both `store.runtime.identity` and an independent SQLite read of `app_identity_v1`, and that the loopback server received no snapshot request after the failed identity commit. All evidence here is static and execution remains `NOT_RUN`.
