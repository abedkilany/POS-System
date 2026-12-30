# R18-A04 progress

Base: `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`  
Branch: `audit/t01c/r18/a04`  
Execution state: `NOT_RUN` for every scoped axis. Tests, Analyzer, Build, app, and Actions were not run.

## Reviewed inputs

- `R17_OPEN_ROUTING_BATCH26.csv`
- `r17/R17_CENTRAL_TRIAGE_BATCH26.csv`
- Existing source and witness paths indexed by those rows

## A04-owned changes

- `SYS-014.permissions`: corrected `test/runtime_audit_r17_a04_w2_sys014_pairing_permission_test.dart` to open the fixture as `DeviceRole.client`. Its two pairing controls are only rendered for an unconfigured client; the default fixture was a host. The test still checks that a restricted actor cannot invoke either control and that identity and sync settings are unchanged. This is a written-test correction only; it has not been executed.

## Axis review and remaining evidence

| Requirement / axis | Owner from routing | Current evidence or gap | Execution |
|---|---|---|---|
| `AUX-011.permissions` | A04-W1 | Existing test exercises restricted access through the LAN controller's injected runner; the indexed requirement also covers Direct child routes. Direct grant/denial behavior is still missing. | `NOT_RUN` |
| `AUX-025.invalid_boundary` | Central + A04 | Existing test persists blank Direct peer identity and observes no loopback request or queue/event change. The controller catches engine errors; central review requires evidence of the production Direct engine rejection path. | `NOT_RUN` |
| `AUX-034.reversal` | A06-W1 | Installed-update reversal/recovery is absent; external dispatch evidence does not prove installer rollback. | `NOT_RUN` |
| `AUX-035.normal`, `.invalid_boundary`, `.permissions`, `.physical_reads_writes`, `.restart` | A03-W2 + A06-W1 | Actual external download route belongs to A03-W2. Controlled browser dispatch and durable evidence remain open; permission policy D08 is approved, but the required route evidence is not present. | `NOT_RUN` |
| `AUX-074.reversal` | A05-W1 | No verified backup or attributable reversal for committed foundation seed/label migration (D09 recovery gap). | `NOT_RUN` |
| `CSH-002.reversal` | A01-W2 | Transfer and cash reconciliation reversal are sequential service calls; there is no atomic combined compensation API. | `NOT_RUN` |
| `CSH-011.calculation` | A06-W3 + actual route owner | PDF calculation/font evidence exists, but decoded semantic text and physical printer delivery are not proven. | `NOT_RUN` |
| `CSH-012.calculation` | A06-W3 | Persisted receipt fields/rendering are witnessed; printer delivery is not. | `NOT_RUN` |
| `CSH-012.retry_idempotency` | A06-W3 | Unknown result needs explicit fresh print; accepted-ID suppression lasts only for the UI lifetime. | `NOT_RUN` |
| `EXP-012.failure_atomicity`, `.concurrency` | A01-W3 | SQLite rollback/retry and coordinator overlap are covered; dialog lifecycle and non-SQLite fallback are not. | `NOT_RUN` |
| `EXP-013.failure_atomicity` | A01-W3 | SQLite category-create rollback/retry is covered; dialog lifecycle and non-SQLite fallback are not. | `NOT_RUN` |
| `EXP-014.failure_atomicity` | A01-W3 | SQLite rename/dependent-type rollback/retry is covered; dialog lifecycle and non-SQLite fallback are not. | `NOT_RUN` |
| `EXP-015.failure_atomicity`, `.retry_idempotency`, `.concurrency` | A01-W3 | SQLite archive/delete rollback and repeat no-op plus coordinator overlap are covered; mounted dialog lifecycle is not. | `NOT_RUN` |
| `EXP-016.failure_atomicity` | A01-W3 | SQLite type-create rollback/retry is covered; dialog lifecycle and non-SQLite fallback are not. | `NOT_RUN` |
| `EXP-017.failure_atomicity` | A01-W3 | SQLite atomic settings path is covered; non-SQLite fallback and cross-dialog lifecycle are not. | `NOT_RUN` |
| `EXP-018.failure_atomicity`, `.retry_idempotency`, `.concurrency` | A01-W3 | SQLite archive/delete rollback, repeat no-op, and coordinator overlap are covered; mounted dialog lifecycle and non-SQLite fallback are not. | `NOT_RUN` |
| `INV-002.sync` | A02-W1 + A04 | Blocked pending owner decisions for sync authority, event identity/payload, branch scope, receiver update path, and ACK/replay. No schema was inferred. | `NOT_RUN` |
| `PUR-001.retry_idempotency` | A02-W3 | Existing source assertions locate persisted create intent; duplicate draft creation through the Workstation route remains unwitnessed. | `NOT_RUN` |
| `PUR-012.concurrency` | A02-W3 | Outer refund flow can return zero after a same-key concurrent commit without re-reading the receipt; service transaction recheck does not cover that early return. | `NOT_RUN` |
| `SEC-013.retry_idempotency`, `.failure_atomicity` | A03-W2 | D01 policy is approved. Stable operation identity requires server-side durable receipt/replay; local rollback cannot undo remote registration/reset. Resume requires coordinated server/local reconciliation and recovery contract. | `NOT_RUN` |
| `SYS-013.sync` | A04-W2 + source owner | LAN snapshot export and pairing import are covered; an independent receiver restart is missing. | `NOT_RUN` |
| `SYS-014.permissions` | Central + A04 | Fixture-role mismatch fixed in the written test as described above. Restricted actor behavior remains unverified until the test is run. | `NOT_RUN` |
| `SYS-014.sync` | Central + A04 | Direct peer session is controlled; WebRTC/signaling negotiation is not exercised. | `NOT_RUN` |
| `SYS-040.sync` | A04 + source owner | Existing witness proves local Direct configuration only; no active peer event/ACK is demonstrated. | `NOT_RUN` |

## Existing witness paths

- A04: `test/runtime_audit_r17_a04_w1_aux011_permissions_test.dart`, `test/runtime_audit_r17_a04_w1_aux025_invalid_boundary_test.dart`, `test/runtime_audit_r17_a04_w2_sys013_lan_pairing_sync_test.dart`, `test/runtime_audit_r17_a04_w2_sys014_pairing_permission_test.dart`, `test/runtime_audit_r17_a04_w3_sys040_client_direct_settings_sync_test.dart`
- Expenses: `test/runtime_audit_r17_a01_w1_exp012_failure_atomicity_test.dart`, `test/runtime_audit_r17_a01_w1_exp012_concurrency_test.dart`, `test/runtime_audit_r17_a01_w1_exp015_retry_test.dart`, `test/runtime_audit_r17_a01_w1_exp015_concurrency_test.dart`, `test/runtime_audit_r17_a01_w1_exp017_failure_atomicity_test.dart`, `test/runtime_audit_r17_a01_w1_exp018_concurrency_test.dart`
- Purchase: `test/runtime_audit_r17_pur001_purchase_dialog_intent_test.dart`, `test/runtime_audit_purchase_return_refund_race_test.dart`
- Cash: `test/runtime_audit_r17_a01_w2_csh011_calculation_test.dart`, `test/runtime_audit_r17_a01_w2_csh012_calculation_test.dart`, `test/runtime_audit_r12_a06_w3_csh012_retry_concurrency_test.dart`

No shared source or test file outside the A04-W2 SYS-014 test was edited. Cross-owner work remains with the owners listed above; no policy or transport schema was invented.
