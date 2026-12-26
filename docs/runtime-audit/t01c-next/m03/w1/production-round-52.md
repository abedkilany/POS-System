# M03 W1 production round 52 — SYS-044 replayed wipe command

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: `SYS-044.retry_idempotency` remains `PARTIAL / UNRESOLVED`; no acceptance is claimed.

## Existing witness and source behavior

The actual LAN access handler treats every response with `wipeRequired == true` as a new reset request. It captures the current device identity, sends an ACK with it, then calls `factoryResetLocalDevice` (`lan_sync_service_io_methods_03.dart:176-198`). The reset replaces device ID and identity (`app_store_persistence_sync_core_maintenance.dart:61-70`) even if the business collections are already empty. No command ID or local completed-wipe marker is consumed in this handler.

Existing unrun witness: `test/runtime_audit_t01c_m03_w1_lan_revocation_retry_test.dart`, selector `replayed LAN wipe command acknowledges each reset identity`, lines 14-74; SHA-256 `c6bc10efe2b46a75d39eac40ae0d0c532619ca3b302a423b80ac1a5999c53f42`. It delivers the same `wipeRequired` body twice. The two acknowledgements use the initial and then first-reset device IDs; the final identity rotates again while in-memory products remain empty. This supports identity instability on a repeated command. It does not establish persistent product post-state or a supported stable replay identity. Execution remains `NOT_RUN`.

Source SHA-256 values: `9194ad8e985751b92163680aa34287a44a8c6712c13ae8b448d306fee27d3d96` (`lan_sync_service_io_methods_03.dart`) and `990ce8494034e8cb55d34ca9cfc4e79a5a6d3a7be2c10fb140260a841cd2d9fa` (`app_store_persistence_sync_core_maintenance.dart`).

## Contract and future evidence

A repeated Host revocation is the same logical command, but the current response body has no explicit command identifier. The owner should confirm whether the Client must preserve the first post-wipe identity across retries or whether each delivery intentionally creates another local identity. Recommendation: one revocation should be idempotent and preserve the first reset result; use an explicit stable command identity or durable completion marker in a later authorized implementation phase.

A future focused witness should replay one identified wipe command through the actual Client route, then independently compare durable `app_identity_v1`, `products_v4`, ACK identities, and subsequent Host redelivery behavior. This existing witness only establishes the visible identity rotation; keep the key partial and open.
