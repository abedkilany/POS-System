# M02-W2 continuation 165

**Prior head:** `4cec6035c0abbbf4ab051336309a711c424b2c1d`.

**Agent configuration:** `gpt-6-luna` / `high` is available in the active runtime; this lane is operating with those settings.

**Execution:** completed a static review and strengthened the existing unrun SET-015 sync witness. No test, analyzer, build, application, runtime, or Actions execution. `SET-015.sync` remains PARTIAL / NOT_RUN; no acceptance is claimed.

## SET-015 local outbox side effects

The existing `AUD-T01C-W15-008 negative-cash setting gates the real cash outflow policy hook` case at `test/runtime_audit_w15_device_policy_test.dart:212-260` invokes the public `updateStoreProfile` owner, then reads the `sync_events` row using the returned `SyncChange.id`. Its independent expected values are `entity_type=store_profile`, `entity_id=store`, `operation=update`, and `payload_json.allowNegativeCashBalance=false`, derived from the explicit fixture input. The case separately reads the persisted `store_profile_v5` row and checks the value.

Added direct counts for `pending_sync_changes.event_id` and `sync_queue.change_id`, comparing each to the returned event's persisted `isSynced` state (zero local pending rows when synced; one pending row and one queue entry when unsynced). This covers the local durable side effects associated with the event. It does not establish remote receiver application or ACK, so the transport-scope gap remains. No source behavior or central ledger changed.

The owner path records the profile event in `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`; the outbox chooses whether to enqueue a Host target in `lib/data/app_store_persistence_sync_core_outbox.dart:145-160,279-305`. Table columns are defined in `lib/core/storage/sqlite/ventio_drift_database_methods_01.dart:141-180`.

The test fixture comes from `support.readyPhase5SqliteStore()` in `test/phase5_manufacturing_transfer_test.dart`; expected payload values are fixed by this test's explicit false profile update. Candidate execution remains NOT_RUN. Full-file SHA-256 and final commit revision are recorded in continuation 166.

## Structural checks

- `git diff --check` passed.
- `evidence.json` parses as JSON and records both durable outbox checks.
- No test or runtime execution.
