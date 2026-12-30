# R18-A05 — SET-001 failure atomicity and sync

**Baseline:** `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`  
**Execution:** `NOT_RUN`

## SET-001.failure_atomicity

**Disposition:** PARTIAL / OPEN_SCOPED_EVIDENCE / NOT_RUN  
**Selector:** `AUD-T01C-R17-A03-W3-SET-001-FA-01` (extended local witness)

The public runtime port delegates to `updateAppIdentityDuringSetup`
(`lib/data/app_store_domains_runtime.dart:68-70`). The implementation writes
the normalized `app_identity_v1` and matching host transport state inside
`runSqliteAuthoritativeTransaction`, refreshes the SQLite mirror after an
exception, and publishes cache/listener changes only after commit
(`lib/data/app_store_identity_users.dart:352-441`).

The focused witness injects a failure on the transport setting write. Its
before/after comparison covers runtime identity, both durable identity
mirrors, loaded transport state and raw SQLite transport row, active user,
current role, remember-login session flag, user and role rows, sync changes,
sync queue, sync event and pending-change counts, and listener count
(`test/runtime_audit_r17_a03_w3_set001_identity_atomicity_test.dart:44-145`).
It then retries the setup identity and verifies the changed store/branch and a
single notification. The session role and remember-login comparisons were
added for this review. The witness remains unexecuted; no remote behavior is
claimed.

## SET-001.sync

**Disposition:** PARTIAL / OPEN_SCOPED_EVIDENCE / NOT_RUN  
**Selector:** `AUD-T01C-R17-A03-W3-SET-001-SYNC-01` (bounded source review)

The setup initializer writes the local identity and transport scalar values;
its path does not create an `app_identity` sync event, pending change, or
queue entry. `SyncDeviceStateStore` persists local transport state. A separate
device-name update path creates an `app_identity` event, but that is not the
indexed setup call. The available receiver applies an `app_identity` change
only when its entity ID matches the receiving device ID
(`lib/data/app_store_sync_apply_payload_ack.dart:113-127`). Thus a local
setup value or outbox marker cannot establish peer application or readback.

D09 requires receiver/readback for real sync obligations and keeps
device-local metadata local. No authorized setup-identity producer/receiver
contract was found that decides whether this bootstrap identity and transport
state should cross devices, which fields are company-owned, or how a receiver
should preserve its own device identity. Resolve that policy and provide an
authorized controlled receiver with readback before claiming sync. No remote
route was invoked and no A03-owned runtime source was changed.

## Source fingerprints

- `lib/data/app_store_identity_users.dart` —
  `9361bda2ceaa319b66e1e670305ce8aad603cd2cefae8408d2e532b20bdb7b14`
- `lib/core/sync_unified/sync_device_state.dart` —
  `7aed6c9a29b8fa5c1f0a57fe4b460c6f48c3399a9e845bcca559d59f885d7959`
- `lib/data/app_store_sync_apply_payload_ack.dart` —
  `2b8a908a1bca1117437a963010687f24abea871f468a6be26d043c40253a6f75`
- `test/runtime_audit_r17_a03_w3_set001_identity_atomicity_test.dart` —
  `01640ed1f69661747221bc11cdb3e371dc0b2c338831c3975cedf6e5e0ef4ccd`
