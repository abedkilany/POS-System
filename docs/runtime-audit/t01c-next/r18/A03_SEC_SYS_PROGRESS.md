# R18-A03 security and sync progress

Base: `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`  
Branch: `audit/t01c/r18/a03`  
Execution status for every key below: `NOT_RUN`. No test, Analyzer, Build, app, or Actions were run.

## Local transaction and replay work

| Key | Source and evidence | R18 source result | Remaining limit |
| --- | --- | --- | --- |
| `SEC-001.retry_idempotency` | `lib/core/services/store_bootstrap_service.dart`; `test/runtime_audit_r17_a03_w3_sec001_retry_idempotency_test.dart` | Existing local bootstrap accepts a caller request ID, stores a digest-keyed durable receipt with setup writes, and checks exact payload/user/password on replay. | This is a local SQLite/bootstrap guarantee only. The LoginGate web registration path and remote registration receipt are separate. |
| `SEC-001.failure_atomicity` | `lib/core/services/store_bootstrap_service.dart`; `test/runtime_audit_r17_a03_w3_sec001_failure_atomicity_test.dart` | Existing local transaction encloses identity/transport, admin role/user, receipt, and catalog defaults; session/cache publication is after commit and rollback refreshes identity mirror. | Does not prove a remote registration transaction or a live UI route. |
| `SYS-018.retry_idempotency` | `lib/data/app_store_identity_users.dart`; `lib/data/app_store_domains_sync.dart`; `lib/core/contracts/sync_domain_port.dart`; `lib/features/settings/settings_page_sync_pairing_actions.dart`; `test/runtime_audit_r17_a04_w2_sys018_host_transfer_retry_test.dart` | Host-transfer request accepts a stable request ID and atomically persists transfer state, sync events, queue rows, and sequence. An exact receipt replay is a no-op; without an ID, an identical still-pending local request is also a no-op. UI retains the intent ID until the action returns successfully. | Direct control-plane request has no shared remote receipt, so retry after remote success/local failure may still repeat remotely. |
| `SYS-018.failure_atomicity` | Same sources; `test/runtime_audit_r17_a04_w2_sys018_host_transfer_failure_atomicity_test.dart` | SQLite-authoritative local transfer request and outbox use one transaction. | Remote delivery/ACK is outside that transaction; no distributed atomicity is claimed. |
| `SYS-019.retry_idempotency` | Same sources; `test/runtime_audit_r17_a04_w2_sys019_host_approval_retry_test.dart` | Host approval writes approved-device state, request state, two transfer events, queue rows, and sequence transactionally. Replay uses a stable request ID (or pending request timestamp fallback) and produces no duplicate local commands. | A Direct control-plane approval is an independent remote operation without server-side receipt/readback. |
| `SYS-019.failure_atomicity` | Same sources; `test/runtime_audit_r17_a04_w2_sys019_host_approval_failure_atomicity_test.dart` | Local approval state and both events now share SQLite transaction. | Remote ACK/approval and local state cannot be made atomic by the client transaction. |
| `SYS-020.failure_atomicity` | Same sources; `test/runtime_audit_r17_a04_w3_sys020_activation_failure_atomicity_test.dart` | Local Host identity, approval marker clearing, activation status, three events, queue rows, and sequence commit together. Runtime identity publishes only after commit, so local write abort preserves Client projection and durable preimage. | The Direct server ACK happens before local activation and remains a separate remote boundary; compensating/reconciling remote activation is not established. |

## Source-confirmed limits and open owner/environment dependencies

| Key | Source fact | Unresolved dependency |
| --- | --- | --- |
| `SYS-022.retry_idempotency` | `lib/features/settings/settings_page_sync_pairing_actions.dart` calls Direct control-plane pairing-code creation. Each accepted call produces a code/result used by UI state. | Backend active-code cardinality and whether consecutive taps are separate intents remain unknown. No stable server request ID or remote replay/readback contract is available in this client patch. |
| `SYS-023.sync` | The Settings clear-pending action reaches local queue cleanup and preserves local identity; no peer event or receiver ACK is emitted by that route. Evidence candidate: `test/runtime_audit_r17_a04_w3_sys023_clear_pending_local_boundary_test.dart`. | A local cleanup route cannot establish peer sync. Requires a supported peer operation/receiver contract or owner disposition that sync is out of scope. |
| `SYS-024.invalid_boundary` | `lib/features/settings/settings_page_sync_monitoring.dart` is the Settings route; the prior Direct client path is retired/unreachable in the current route. | No supported remote caller/route exists here to observe an actual request rejection or 400 boundary. Keep route/environment open. |
| `SYS-024.failure_atomicity` | Device suspend/delete operations combine local permission/registry changes with Direct control-plane calls in Settings. | Product owner must define which local state is authoritative after remote failure, and whether to queue, roll back, or report partial completion. |
| `SYS-025.concurrency` | Current monitoring route does not expose an active remote revoke route with a controlled receiver. | No supported route/interleaving or owner-defined semantics to observe; keep route/environment open. |
| `SYS-025.failure_atomicity` | Remote revoke response/readback is unavailable in the current route. | Failure behavior needs a supported remote contract and owner-defined local/remote reconciliation. |
| `SYS-026.failure_atomicity` | Current Direct management route lacks a supported remote readback and recovery/compensation caller. | Recovery/compensation contract and owner direction remain unavailable. |
| `SYS-044.retry_idempotency` | `lib/core/services/lan_sync_service_io_methods_03.dart` accepts a remote wipe marker and responds with an ACK; no stable Host command ID / durable Client receipt is defined in that exchange. | Requires a coordinated Host/Client contract with command ID scoped to store/branch/device, durable receipt, and replay ACK behavior. |
| `SYS-044.failure_atomicity` | Wipe ACK may precede local reset; reset failure can leave the Host believing the destructive operation completed. | ACK, reset, and durable receipt need a shared recovery contract. A local SQLite transaction cannot make the peer ACK atomic. |

No source fact above establishes live network behavior or execution. All referenced candidate witnesses remain unrun and all batch dispositions remain `NOT_RUN` pending central review.
