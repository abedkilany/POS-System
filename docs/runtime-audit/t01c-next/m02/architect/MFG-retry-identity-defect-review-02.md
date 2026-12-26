# MFG retry identity — source defect proposal 02

- Affected keys: `MFG-002.retry_idempotency`, `MFG-006.retry_idempotency` (manager-direct ownership).
- Current central dispositions at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`: both `PARTIAL / TEST_ONLY / NOT_RUN`.
- Manager proposal: retain `PARTIAL`, change category to `IMPLEMENTATION_DEFECT`. This is a source-backed hypothesis for central review, not a central acceptance or observed runtime failure.
- Source revision: implementation baseline `02b8cef554d2caf26b485b6813e366963d97ee49`, unchanged in the manager branch source.

## Shared source finding

Both indexed owner routes call `_recordSyncChange` for every method invocation and accept no stable request/idempotency identity:

- BOM update: `lib/data/app_store_manufacturing.dart:535-542`.
- Open-order update: `lib/data/app_store_manufacturing_order_lifecycle.dart:62-68`; the SQLite-authoritative branch persists the order and returns without flushing the sync dirty set at `:69-85`.
- Outbox: `lib/data/app_store_persistence_sync_core_outbox.dart:99-102` mints a fresh envelope ID per call; `:129-159` creates and appends a new `SyncChange` to the observable list and dirty set. No replay-key lookup or deduplication is present in this path.

The central M02 oracle treats repeating the same logical update as one event/command. With no stable caller request ID, the current path emits a new envelope for each identical retry and cannot distinguish a transport retry from a second deliberate update with equal fields. The existing MFG-002 witness at `test/runtime_audit_w13_manufacturing_test.dart:389-413` expects two durable update events; the MFG-006 witness at `:947-966` also expects two after replay, while its durable query is ahead of the SQLite path's flush boundary. These witnesses do not meet the central single-intent oracle.

## Candidate evidence

The two isolated, unexecuted candidates are on manager branch `0f5ee84cb189ba4280269a7e65df7e33ab7c06be`:

| Requirement | Candidate and exact selector | SHA-256 | Fixture and assertions |
|---|---|---|---|
| `MFG-002.retry_idempotency` | `test/runtime_audit_t01c_m02_manager_mfg002_retry_idempotency_test.dart:10-96`, `replaying the same recipe edit keeps one durable update event` | `f6aa0540ad4839d63a53f739d7fd4bd82edc738441d4d1941138e821f7bce0a5` | Isolated SQLite store, raw cost 4, output quantity 4, component quantity 5; two same-intent calls through the BOM owner route. Independently derived checks: durable revised BOM row and exactly one update event whose payload matches ID/name/output quantity. |
| `MFG-006.retry_idempotency` | `test/runtime_audit_t01c_m02_manager_mfg006_retry_idempotency_test.dart:11-105`, `replaying the same open-order edit keeps one queued update` | `fbf913957e6ce31fc2722cbc2806b5e85ff19f08fec1697ac22cea69ee620f8b` | Isolated SQLite store with a BOM and warehouses, order started at quantity 2; two same-intent edits through the open-order owner route. Independently derived checks: durable order row at quantity 5 with requested BOM/notes and exactly one observable queued update command with the requested payload. It does not pretend the queue was flushed into `sync_events`. |

## Invariant, minimal future repair, and disposition

For a retry of one accepted edit request, one stable request identity must map to one durable state mutation and one event/command. A separately submitted edit gets a different request identity even when its fields equal a previous edit. Minimal future production direction, outside current authority: carry a stable UI request/idempotency key through retries and deduplicate that key at the owning persistence/outbox boundary. The focused regression witness should replay one key, assert a single durable row/outbox effect and payload, then submit a distinct key with equal fields and assert the separately authorized operation's contract.

Both candidates assert the central oracle but are unrun, and current source contradicts the expected counts. Keep both `PARTIAL / IMPLEMENTATION_DEFECT / NOT_RUN`; neither is eligible for `ACCEPTED_NOT_RUN`. Production remediation and runtime execution are outside this assignment. No owner policy is invented: the central oracle supplies the retry outcome; the missing request identity is the implementation gap.

