# M03 W1 production round 62 — SYS-026 permanent-delete failure boundary

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No test, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Exact key: `SYS-026.failure_atomicity`.
- Current central disposition: `PARTIAL / W20-RETRY-AND-ACK` (`before_status=MISSING`). The 75-key W1 ledger remains authoritative; no central-ledger edit is proposed here.
- Source revision: `02b8cef554d2caf26b485b6813e366963d97ee49`; the branch changes since that source revision are audit artifacts and a separate Direct-pairing test only.

## Exact source order and limit

Settings confirms permanent deletion, then `_permanentlyDeleteDeviceRecord` saves LAN settings after removing `pairedDevices` and `hostRegistry`, removes peer state, and calls `markDeleted` (`lib/features/settings/settings_page_sync_monitoring.dart:275-300`, helper at `:201-223`). The helper's awaited durable writes are separate: LAN settings, peer-state JSON (`lib/core/sync_unified/sync_device_state.dart:695-705`), then deletion/pending/suspension/token keys (`:832-855`). The settings handler then calls Direct `DELETE /api/sync/devices` only after the local helper returns (`lib/core/services/direct_control_plane_service_methods_03.dart:284-311`). The result is ignored by the caller. Source SHA-256: `73c54d4e6bc38289938c10b65672df64da9531684af163b87817f1d0969ca614` (settings handler), `32f9ac10689c2ffa3a5f9c74a5ab0695e24ed70844fa86d8d84970d869897f03` (Direct method).

This sequence exposes multiple awaited persistence and network boundaries but does not itself prove a runtime failure or the result of an injected failure. A failure at any local write can leave preceding keys updated; a Direct failure occurs after local deletion. No source-level compensation or transaction spans those boundaries. Keep the scoped result partial until an exact behavioral witness covers a selected post-mutation failure, independently queries local durable state, and observes Host/client wipe or Direct outcome required by the contract.

## Existing evidence and whether it closes this key

The existing unrun test `test/runtime_audit_t01c_m03_w1_device_delete_cross_module_test.dart:18-131`, selector `permanent device delete updates the host registry and Direct control plane`, drives the actual Settings route and asserts one successful Direct DELETE, removal from Host registry/paired settings, `deletedDeviceIds` membership, and removal from wipe-pending. Test SHA-256: `8db52dbfa2930f533e474e86063b02bf9f2b6ee26f5b997cd960a53ad201cd15`. It is a successful cross-module witness; it does not inject a write/transport failure, compare exact durable pre/post images after failure, or prove Client wipe completion. Prior approved `.permissions` and `.cross_module` axes are distinct.

The remaining independent work is an authorized focused failure scenario in an isolated durable fixture: inject a chosen post-mutation local write failure and/or Direct DELETE failure, then independently query every affected local key, Host pending state, and a subsequent Client wipe/retry outcome. This lane cannot execute that scenario under the static-only restriction, and the existing success witness cannot stand in for it. No new test declaration is added because it would merely restate the pre-existing gap without producing behavioral evidence.

## Review result

No status, category, ownership, or execution change is proposed. `SYS-026.failure_atomicity` stays `PARTIAL / W20-RETRY-AND-ACK / NOT_RUN`. The evidence identifies an exact boundary and the specific missing assertions; the independent candidate acceptance opportunity identified in this continuation is `AUX-069.retry_idempotency`, recorded separately in round 60 and reported to the architect for closure review.
