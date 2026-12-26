# M02-W2 continuation 175 — Priority A seam review

**Baseline:** central ledger/reconciliation `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`; W2 branch `audit/t01c/closeout/m02/w2`, prior head `a3bb4c75e8350f9bfd1b7dbd84968ff00a035c66`.

**Execution:** source and test review only. No test, analyzer, build, app, runtime, Actions, production/source change, or ledger change. No new ACCEPTED_NOT_RUN proposal is eligible from this review. All execution remains `NOT_RUN`.

## Priority B — four TEST_ONLY rows, transport alternatives checked

The required assertions are an actual controlled remote receive/ACK for `SET-012.sync` and `SET-015.sync`, and the persisted suspension behavior reached through the real LoginGate resume action and applicable peer boundary for `SEC-014.physical_reads_writes` and `SEC-014.restart`.

- W2's existing `test/runtime_audit_sync_peer_roundtrip_test.dart` (SHA-256 `0b5151f8eb70bdc87f615d2dd2ed09ee1b68ef4a392d7e2eb5dc1b7077691fce`) uses `_InMemoryHostPeer` overrides for both `pushPendingOnly` and `pullChangesOnly`; it directly marks local changes acknowledged and applies an in-memory host change. It is useful adapter behavior evidence, but does not invoke `/changes/push`, `/changes/pull`, or host `/changes/ack` and cannot witness a real controlled receiver.
- `test/lan_sync_transport_adapter_test.dart` (SHA-256 `3da77901d73a3101c791a9810e49797f5f5062f007f183ef3d3cd4e2f9788cbd`) overrides push and pull with synthetic results. It does not provide the required transport boundary. `test/direct_peer_protocol_realtime_test.dart` (SHA-256 `d4cc8228445166dc1734b16b7c6ab26ffad72b6dffcbc9780a2fe92c37d47525`) only forwards protocol events through a fake secure session.
- A real LAN server route exists: `lib/core/services/lan_sync_service_io_methods_02.dart:222-265` serves changes and persists peer ACK state; `:268-300` receives client changes through `acceptClientChangesOnHost`. Production `LanSyncService.startHost` binds its process-wide static server and discovery socket (`lib/core/services/lan_sync_service_io_methods_01.dart:317-334`). There is no existing independent two-AppStore real-peer test fixture in the checked tests. The existing in-memory AppStore fixture and `SqliteMigrationManager` test helper each expose one shared local database, so a second AppStore over that state would not be an independent durable receiver. The loopback `HttpServer` fixture in `test/runtime_audit_owner_remote_before_local_persistence_test.dart` serves the owner control-plane API, not LAN sync. Reusing it as a hand-written imitation of `/changes/*` would violate the real-peer requirement.
- `SEC-014` has an additional route gap: the actual action is the LoginGate button (`lib/features/security/login_gate_page.dart:221-235`), and `UnifiedSyncFactory.activeEngine` selects a concrete service/adapter (`lib/core/sync_unified/unified_auto_sync_controller.dart:121-132`). The existing W3 restart candidate calls local mark/clear methods directly and reopens local AppStore state; it does not drive that action through an actual peer. Local projection evidence cannot be upgraded to the required peer result.

**Concrete blocker / next dependency:** a supported isolated two-peer fixture that runs the actual LAN service protocol with separate durable AppStore databases, plus a way to route the LoginGate action through that fixture for SEC-014. Until such a fixture already exists or is authorized/available, keep all four rows `PARTIAL / TEST_ONLY / NOT_RUN`. No local-only or fake-transport proposal is submitted.

## Priority A — shared-route clusters reviewed

### Store profile persistence and policy

Keys: `SET-001.failure_atomicity`, `SET-001.sync`, `SET-004.concurrency`, `SET-004.failure_atomicity`, `SET-007.concurrency`, `SET-007.failure_atomicity`, `SET-015.invalid_boundary`, `SET-015.concurrency`, `SET-022.invalid_boundary`, `SET-022.concurrency`, `SET-022.failure_atomicity`.

Existing actual-owner witnesses were rechecked. `SET-001.failure_atomicity` injects the `app_identity_v1` settings write failure and independently reads both durable key stores; it records a changed in-memory identity against unchanged durable preimages (`continuation-83.md`, `test/runtime_audit_w14_store_currency_test.dart:816-853`). This exposes a split and does not establish the required atomic outcome. `SET-004.failure_atomicity` similarly exposes cache/profile and outbox changes against the durable profile preimage (`continuation-147.md`); its source order is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-360` followed by independently launched dirty writes in `lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-473`. The same test file's currency/profile concurrency candidate checks a coherent durable snapshot, but has no deterministic interleaving barrier or approved winner rule (`continuation-147.md`; SHA-256 `c051e8f5b769763b0beaa5f3f2dfc2bdf325274ddecbf9d2b0cbb7ca19e2c4ca`). `SET-022.invalid_boundary` drives malformed persisted currency strings and checks normalization while the raw durable rows remain unchanged (`continuation-169.md`). `SET-015.invalid_boundary` checks malformed persisted cash policy reaches the documented runtime fallback and consumer denial (`continuation-101.md`; `test/runtime_audit_w15_device_policy_test.dart`, SHA-256 `d2c45588f8c983f1f59dbab08e7554af9f4fdc51a8ce24014b6e53c8b8282d10`). The SET-012 printer path adds exact local event/outbox payload assertions, but cannot close its sync axis (`continuation-171.md`; SHA-256 `5c815384afe2f17c6e746fc710fd209937c4bfb6aa676e3fdaeaf5bae1759bc3`).

**Why no incremental closure:** failure candidates reveal partial writes rather than a successful rollback/compensation contract; concurrency witnesses lack the exact required controlled schedule/winner semantics; malformed persisted-value candidates do not prove invalid interactive input handling or durable repair; profile sync remains local-only. Existing owner decision packet `decision-questions.md` already groups profile replay/version/timestamp/duplicate-event semantics. Do not add competing business or recovery oracles.

**Next dependency:** approved profile failure/recovery and concurrent-writer outcome semantics for the relevant failure axes, and the existing isolated real-peer fixture described above for sync. No additional static assertion can truthfully turn the observed split or local outbox into atomicity or remote application.

### Barcode label print dispatch

Keys: `BAR-002.physical_reads_writes`, `BAR-002.retry_idempotency`, `BAR-002.concurrency`, `BAR-002.failure_atomicity`, `BAR-002.restart`.

`test/runtime_audit_t01c_m02_w2_barcode_print_replay_test.dart` (SHA-256 `e8e6d1c9af589c581936bd6ff558f7a34adcde2a1cb9aa3ee2f550c671fa01fe`) drives the real BarcodeLabelsPage action and captures the generated PDF bytes at the `PrintingPlatform` seam. It observes a rejected first platform return followed by a successful second return, reloads the page, checks preference persistence and independently reads product durable rows. Its concurrency case uses two real page instances and gates overlapping print callbacks. Those are bounded dispatch/output facts; the platform seam does not reveal whether the rejected job had an external print side effect, a durable delivery receipt, or a replay identity. `%PDF-` proves only a PDF-shaped artifact, not its label content or exact output contract.

**Why no incremental closure:** adding another assertion to the same synthetic platform boundary cannot establish physical printer side effects, idempotency receipt, or failure atomicity at the external device. The old witness's managed callback only sees bytes before platform delivery.

**Next dependency:** a supported printer/device integration observation that provides a durable job result/identity, or an owner-defined delivery/duplicate contract plus its approved observable receipt. No such seam is present in the checked test set.

### Inventory costing, overrides, supplier pricing, and export

Keys: `INV-003.invalid_boundary`, `INV-003.retry_idempotency`, `INV-007.failure_atomicity`, `INV-025.retry_idempotency`, `INV-027.concurrency`, `INV-031.physical_reads_writes`, `INV-031.reversal`.

`INV-003.retry_idempotency` now directly reads durable settings and its compatibility mirror after repeated costing-method selection and checks stable local history (`continuation-167.md`; `test/runtime_audit_stock_settings_test.dart`, SHA-256 `61153d6873f7eff4571853007d9a3b090c8e365307c9152f8797d221d4119fae`). This does not establish a stable request identity or repeated business intent at the indexed retry boundary. Its invalid-boundary companion injects persistence failure, which also cannot prove the specified invalid input outcome. `INV-007.failure_atomicity` has an injected business-row failure witness, but durable vs in-memory postimages are split rather than demonstrating rollback. `INV-025.retry_idempotency`'s source review found no supported replay identity for the selected inventory intent (`continuation-141.md`). `INV-027.concurrency` uses the existing file-picker seam for overlapping SQL-result exports, not an inventory write transaction; the cited test compares generated CSV outputs (`continuation-18.md`).

`INV-031.physical_reads_writes` and `INV-031.reversal` are a separate warehouse-transfer draft route. The existing add/remove candidate is local draft behavior (`continuation-46.md`); it does not independently read the exact persisted artifact or prove an attributable compensating reversal. The indexed `INV-031.invalid_boundary` is a separate ENVIRONMENT blocker: the public removal action binds a rendered row and no public numerical-index entry point was found (`continuation-171.md`).

**Why no incremental closure:** these are distinct boundaries (costing preference, inventory row mutation, export file generation, warehouse-transfer draft mutation); no one existing fixture supplies a meaningful invalid contract, stable retry identity, successful failure recovery, or a durable concurrent-writer invariant. Repeated assertions over the current pre/postimages would only restate partial evidence.

**Next dependency:** an approved exact invalid/retry identity for costing and inventory intents, an authorized rollback/recovery outcome for row persistence failure, and a specified export concurrency contract if `INV-027` is intended to be a shared-output conflict rather than independent file generation. For `INV-031`, define the durable artifact and reversal linkage for row removal; the separate invalid-boundary key needs a reachable stale-row interaction or authoritative applicability decision.

### Product pricing and supplier-price mutations

Keys: `PRD-007.retry_idempotency`, `PRD-017.failure_atomicity`, `PRD-020.concurrency`, `PRD-020.failure_atomicity`, `PRD-023.retry_idempotency`, `PRD-024.failure_atomicity`.

Existing witnesses directly cover the public owner routes and durable SQLite postimages. `PRD-017.failure_atomicity` captures the attempted cache override against the unchanged override row/count (`continuation-122.md`). `PRD-020.failure_atomicity` identifies attempted update data in the event log while the supplier-price row remains at its preimage (`continuation-133.md`). `PRD-020.concurrency` overlaps stale-input updates and reads row cost/version/history plus event count; the candidate detects a lost earlier history transition instead of proving safe concurrency (`continuation-134.md`). `PRD-023.retry_idempotency` source review finds no request identity to distinguish retry from a new same-value pricing action (`continuation-128.md`). The remaining candidates are indexed in their existing continuations (`continuation-29.md` for PRD-007 and `continuation-132.md` for PRD-024).

**Why no incremental closure:** the failure witnesses show divergent partial postimages; the overlap witness demonstrates history loss; retry needs business identity/idempotency semantics. A stronger assertion of those observed outcomes would document a suspected defect, not meet the required successful invariant.

**Next dependency:** owner-approved compensation/rollback behavior and replay identity for pricing mutations, or a source repair authorization outside this static assignment. `PRD-020.concurrency` also needs an approved history merge/winner invariant before it can be asserted as a passing candidate.

### Product CSV sync and startup session invalidation

Keys: `PRD-025.sync`, `AUX-061.failure_atomicity`, `AUX-061.sync`.

`PRD-025.sync`'s historical locator is absent in this checkout; the present CSV test is a source-contract check and does not invoke the indexed export/save route (`continuation-22.md`, `continuation-113.md`). No matching actual route witness or safe existing fixture was found in the current test set. `AUX-061` does have a startup invalidation fixture: a forced second session-key write failure leaves split durable flags and invalidated runtime flags, while the successful local path clears two local keys and does not write a sync event or pending change (`continuation-02.md`). Its source route is `lib/data/app_store_startup_migrations.dart:55-69`.

**Why no incremental closure:** the CSV locator is unavailable and source-only assertions do not satisfy the route. For AUX-061, a stronger no-event assertion cannot prove a sync requirement; the startup branch has no sync owner/payload/receiver. The failure case is a partial state, not atomic invalidation.

**Next dependency:** identify/authorize the actual PRD-025 UI/export route and persistence seam; for AUX-061, determine whether sync applies to local startup credential invalidation and define recovery semantics if both session keys must clear atomically.

### Suspension resume action

Keys in Priority A: `SEC-014.retry_idempotency`, `SEC-014.concurrency`, `SEC-014.failure_atomicity`, `SEC-014.sync` (with the four Priority B physical/restart keys above).

The indexed action reaches `activeEngine(...).syncNow()` through LoginGate; the factory has no injected engine/adapter parameter (`continuation-04.md`; source references above). Existing local suspend/clear tests do not let the action receive a controlled peer outcome or expose a durable event identity. `SEC-014.permissions` stays in the separate owner decision packet.

**Next dependency:** same isolated real-peer/action fixture as the Priority B blocker, plus owner decision on whether the suspended unauthenticated client may initiate this operation before a permissions assertion can be proposed.

## W2 disposition at this review boundary

No new proposal IDs. The 36 Priority A UNRESOLVED rows remain open; the four TEST_ONLY rows remain open. Existing partial evidence, hashes, selectors, and dispositions remain in the prior per-key continuations and `open-key-index.md`. The blockers above name the specific next dependency for each shared route cluster; no additional witness can satisfy the full missing invariant under current authority and fixtures.
