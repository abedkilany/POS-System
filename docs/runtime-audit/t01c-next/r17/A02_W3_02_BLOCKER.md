# R17-A02-W3-02 — INV-002.sync blocker

**Disposition:** `BLOCKED` on an owner-approved sync contract; execution remains `NOT_RUN`.

## Source trace

- `lib/data/app_store_core_loading.dart:543-560` reads and writes `sale_warehouse_v1_<storeId>_<branchId>`. The value is branch-scoped and the setter delegates to `LocalDatabaseService.setString` without recording an outbox change.
- `lib/core/storage/sqlite/sync_sqlite_store.dart:15-27` recognizes only sync changes, sync queue and sync sequence keys as sync-backed scalar keys. The sale-warehouse key is not among them.
- `lib/models/store_profile_split_02.dart:3-90` defines `StoreProfile`; it has no sale-warehouse field.
- `lib/core/services/sqlite_sync_state_service_methods_03.dart:134-143` applies a `store_profile` event by writing the store-scoped `store_profile_v5` payload. It provides no branch-scoped sale-warehouse receiver.
- `docs/runtime-audit/t01c-next/r17/A02_ASSIGNMENTS.csv` marks the central action for INV-002 as “Resolve missing exact handover for inventory write/reversal and receiver; recover prior witness, coordinate authoritative writer and sync receiver.” The assignment basis describes shared profile/configuration state but does not define its event identity, payload, branch scoping, or receiver mapping.

## Required handover to unblock

The owners of the setting writer and sync receiver (A02/A04 per the prior cross-team routing) must specify whether this branch-scoped preference is sync-authoritative, and if so its stable event identity, payload including branch scope, serialization, receiver update path, and acknowledgement/replay behavior. The current `store_profile` event is not a safe substitute because it is store-scoped and has no matching field. No source or witness change was made that would invent that contract. Existing sale-warehouse tests cover persistence, sale routing, and permissions, not a receiving device or a sync event.
