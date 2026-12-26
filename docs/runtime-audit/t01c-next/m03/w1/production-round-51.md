# M03 W1 production round 51 — SYS-044 Host wipe ACK/reset boundary

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: `SYS-044.failure_atomicity` remains `PARTIAL / IMPLEMENTATION_DEFECT`; this is an unrun source-backed failure-order concern, not a runtime failure claim.

## Source trace, invariant, and risk

`LanSyncService._handleLanAccessResponse` captures the pre-reset device identity, awaits `_confirmLanWipe`, then calls `factoryResetLocalDevice(enforcePermission: false)` (`lan_sync_service_io_methods_03.dart:176-198`). `_confirmLanWipe` posts the old identity to `/device-wipe-ack` before the reset (`:209-234`). The Host endpoint validates that acknowledgement and returns `wipeConfirmed: true` (`lan_sync_service_io_methods_02.dart:91-118`); its source comment says the row remains Wipe Pending until Permanent Delete.

The reset implementation clears product and other business collections in memory, replaces device identity, then makes multiple settings writes and finally `_saveAll()` (`app_store_persistence_sync_core_maintenance.dart:28-93`). A SQLite abort on the products write can therefore leave runtime products empty and new standalone identity while the durable `products_v4` value remains the preimage. The relevant invariant is that a received wipe command must not be represented as completed unless the local reset has durably reached its defined postcondition, or the Host must retain and redeliver the command until that postcondition is confirmed. Because the Host's current ACK only marks receipt and keeps Wipe Pending, whether an admin can permanently delete the pending row before a failed client reset recovers remains a key end-to-end policy/evidence gap.

Existing unrun witness: `test/runtime_audit_t01c_m03_w1_lan_revocation_failure_atomicity_test.dart`, selector `LAN wipe ACK can precede a failed local reset commit`, lines 14-72. It captures the ACK body with the old device ID, injects a `products_v4` SQLite abort, and observes failed sync, empty in-memory products/new standalone identity, and the original durable product row. It does not establish what the Host does after the failure or whether retry reaches the Client before administrative Permanent Delete. SHA-256: `37ad44d3c3e479b46a3bd385f0041f2a7a56a6f37524a70de643e1c9af9c78cc`.

Source SHA-256: `9194ad8e985751b92163680aa34287a44a8c6712c13ae8b448d306fee27d3d96` (`lan_sync_service_io_methods_03.dart`), `4eeeb0268a4f8c12343190581bc79cb91f6cf21f95bf86001b1b16caaec3c61c` (`lan_sync_service_io_methods_02.dart`), and `990ce8494034e8cb55d34ca9cfc4e79a5a6d3a7be2c10fb140260a841cd2d9fa` (`app_store_persistence_sync_core_maintenance.dart`).

## Focused future test and remediation boundary

No production change is authorized. Future verification should drive the actual Host and Client routes with a local durable reset failure, then check the Host's pending-wipe state and a subsequent redelivery attempt as well as independent SQLite and runtime postimages. A minimal remediation candidate depends on the approved ACK meaning: if ACK means reset complete, defer it until the local reset commits; if it only means command received, prove that Host retries while pending and cannot retire the command before the Client confirms durable wipe completion. The existing witness covers only the client-side split, so the key remains partial. Execution remains `NOT_RUN`.
