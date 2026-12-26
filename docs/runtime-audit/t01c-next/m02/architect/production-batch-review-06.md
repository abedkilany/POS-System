# M02 architect static review — repeated profile operations

Static source/test review only. No tests or runtime commands were run. All evidence remains `NOT_RUN`.

The W2 profile candidates invoke `updateStoreProfile` twice with the same requested value, then directly compare durable profile/mirror rows and sync-event payloads. The profile row remains singular while each call writes its own event and, when unsynced, event-linked pending/queue rows. These witnesses characterize duplicate local effects, not a deduplicated replay contract. Keep `SET-012.retry_idempotency`, `SET-014.retry_idempotency`, and `SET-015.retry_idempotency` `PARTIAL` / `NOT_RUN`; no stable caller request identity or owner-approved retry rule is supplied.

For the negative-stock and negative-cash failure candidates, injected settings-row errors leave cache (and, for cash, AccountingService policy) at the attempted value while the durable settings/mirror rows remain preimages. The separately persisted sync event and linked outbox effects carry the attempted payload; reload returns profile/accounting state to the durable preimage while the event remains. These are direct failure-split observations, not rollback/compensation. Keep `SET-014.failure_atomicity` and `SET-015.failure_atomicity` `PARTIAL` / `NOT_RUN`.

Refs: `lib/data/app_store_persistence_sync_core_maintenance.dart:343-360`; `lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-479`; `lib/core/storage/sqlite/sync_sqlite_store.dart:86-180`; the three W2 test files named in `M02-remaining.csv`.
