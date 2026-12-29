# A03 W3-08 — SET-001.sync

- **Result:** PARTIAL / NOT_RUN. This is source tracing only. No tests, sync
  transport, receiver, remote peer, or readback were run.
- **Indexed operation:** `AppStoreRuntimeDomainPort.updateIdentityDuringSetup`
  delegates to `updateAppIdentityDuringSetup`
  (`lib/data/app_store_domains_runtime.dart:68-70`). The setup service calls it
  while creating the local Host identity
  (`lib/core/services/store_bootstrap_service.dart:167-168`).
- **Local payload/state written:** The initializer stores the normalized
  `app_identity_v1` JSON and stores/repairs
  `host_authoritative_sync_device_state_v1` with device/store/branch/host IDs
  and active transport (`lib/data/app_store_identity_users.dart:384-424`,
  `lib/core/sync_unified/sync_device_state.dart:328-365,438-445`). The setup
  service transaction also writes local roles, user, receipt, and default
  catalog records (`lib/core/services/store_bootstrap_service.dart:167-208`).
  The W3-07 NOT_RUN witness covers rollback and retry for the exact runtime
  initializer and compares identity/transport, business/session, and outbox
  preimages. It does not establish peer delivery.
- **Outbox/payload trace:** This initializer directly uses
  `LocalDatabaseService.setString` for the identity and transport scalar keys;
  its body does not call `_persistBusinessAndSync`, `_recordSyncChange`, or
  `_saveSyncStateOnly` and does not create an `app_identity` SyncChange. The
  same file's separate `updateDeviceName` operation explicitly creates an
  `app_identity` update with `_persistBusinessAndSync` or `_recordSyncChange`
  (`lib/data/app_store_identity_users.dart:73-103`). This distinction means
  that an identity/transport local value from initialization is not evidence
  of a setup-generated sync payload or queue item.
- **Receiver path:** The SQLite remote-change consumer handles
  `app_identity` only when `change.entityId == context.deviceId`; it preserves
  the receiving device's local role, platform, and host-device ID before
  persisting the safe identity (`lib/core/services/sqlite_sync_state_service_methods_03.dart:143-164`).
  The AppStore fallback receiver has the same entity/device equality guard
  (`lib/data/app_store_sync_apply_payload_ack.dart:113-130`). Thus an event
  created by a setup device is not shown to update another device's local
  identity unless that receiver path's own-device identifier matches. The
  durable remote queue consumer is `pendingSyncChangesForTarget`, which reads
  pending event plus queue rows for a target
  (`lib/core/services/sqlite_sync_state_service_methods_01.dart:295-336`);
  no source path from this initializer to that queue was found.
- **Conclusion/limit:** The source establishes local durable initialization
  and an available receiver for separately-created `app_identity` events. It
  does not establish that initialization produces a sync event, that a
  receiver accepts this setup identity, or that any remote peer applied or
  read back identity/transport state. Keep PARTIAL / NOT_RUN.
- **Continuation point:** With the approved D09 route and an authorized
  controlled receiver, first define whether bootstrap identity and transport
  state are intended to cross devices. Then trace a concrete producer event
  into `pending_sync_changes` / `sync_queue`, deliver it through the supported
  LAN or Direct receiver, and read back the receiver's local identity and
  transport state. Include both matching and nonmatching device IDs and retain
  the receiver's role/host identity policy. Do not infer application from a
  local outbox marker or transport cursor.
