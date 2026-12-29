# R17-A03-W2-13 — SET-015.sync

Execution: `NOT_RUN`.

The indexed Settings switch saves `allowNegativeCashBalance` as part of `StoreProfile`. `updateStoreProfile()` in `lib/data/app_store_persistence_sync_core_maintenance.dart` passes `normalizedProfile.toJson()` to `_persistBusinessAndSync()` with entity `store_profile`, entity ID `store`, operation `update`. For SQLite-authoritative state, that helper commits the profile row, sync change, queue item and sync sequence in the same SQLite transaction; the local cache and AccountingService policy are published only after commit. This proves local durable/outbox intent in source, not receiver application.

Receiver source exists: `_applyRemoteSyncChanges()` routes a `store_profile` change to profile persistence, and `app_store_sync_apply_payload_ack.dart` reconstructs the receiver profile with `StoreProfile.fromJson(payload)` and calls `AccountingService.configureMoneyPolicy()`. Those code paths identify how a peer can apply the policy and how a receiver-side apply assertion is structured. They are not evidence that a peer received this particular negative-cash payload or that its durable profile and active policy match it.

Prior evidence gap: the W15 negative-cash selector observes `store.sync.changes` locally and tests the cash policy hook/reload. The routed R12 review states that local profile-stream evidence does not establish remote application; its separate drawer delta witness covers different fields. No immutable witness was found that drives the indexed negative-cash switch through an authorized transport, then independently reads the peer's saved `StoreProfile.allowNegativeCashBalance` and active `AccountingService.allowNegativeCashBalance` after receiver apply/reload.

Remaining evidence needed: an authorized sender/receiver fixture that invokes the exact negative-cash route, observes the committed local outbox item, delivers it through the actual supported transport, and independently reads the receiving profile plus active cash-outflow policy after reload. A local payload, queue row, or generic receiver handler assertion alone does not meet that boundary. No transport or receiver was run.
