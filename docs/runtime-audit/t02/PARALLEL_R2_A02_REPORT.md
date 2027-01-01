# A02 — T02 Round 2 independent static re-audit

## Scope and method

- Repository: `abedkilany/POS-System`; working branch: `audit/t02/parallel-r1-a02`.
- R2 baseline: `d17444bbdf558a212cac596a8b7c384d8dbb8e13`.
- Central quality gate read in full from `audit/t02/review-wave01` at `49ad3b46c20b659bcf357caa7e3c21192c3bab56`; it was fetched/read without merge or checkout into this branch.
- Reconciled the complete 454-row A02 assignment list against retained R1 case-specific evidence, actual current source paths, witness files/ranges, and all 16 applicable WAVE04 integrated routes. Re-traced the high-risk inventory, costing, supplier-price, product mutation, retry, concurrency, and accounting routes to the persistence/outbox boundary. No test selector was executed.
- All 454 assignments have an R2 disposition; cases not re-audited: 0 (unreviewed/PENDING: 0). All execution values are `NOT_RUN`. No app, tests, analyzer, build, or Actions were run. No application/test/Main/central-register file was changed. R1 evidence/report remain intact.

## R1 → R2 disposition

| Classification | R1 | R2 |
|---|---:|---:|
| `REVIEWED_VALID_NOT_RUN` | 447 | 431 |
| `REVIEWED_DEFECT_NOT_RUN` | 0 | 6 |
| `REVIEWED_INCONCLUSIVE_NOT_RUN` | 7 | 17 |
| Total assigned | 454 | 454 |

The seven R1 inconclusive cases were retained as inconclusive: `PRD-009.failure_atomicity`, `PRD-009.invalid_boundary`, `PRD-009.normal`, `PRD-009.permissions`, `PRD-009.physical_reads_writes`, `PRD-009.restart`, and `PRD-009.sync` (7 cases). Ten additional cases were downgraded from valid to inconclusive because the exact route/witness does not establish the requested concurrency, same-request replay, or mapped operation. Six cases changed from valid to defect on concrete source/witness evidence, including `PRD-024.failure_atomicity`, whose authored witness asserts an obsolete source fragment. The exact old/new classification and per-case reason are in the evidence CSV.

R2 inconclusive cases (17):

- Existing unresolved: all seven `PRD-009.*` rows listed above.
- New scope gaps: `BAR-004.retry_idempotency`, `INV-005.retry_idempotency`, `PRD-002.retry_idempotency`, `PRD-012.retry_idempotency`, `PRD-013.retry_idempotency`, `PRD-016.retry_idempotency`, `PRD-017.retry_idempotency`, `PRD-024.retry_idempotency`, `PRD-026.retry_idempotency`, and `PRD-027.retry_idempotency`.

The retry downgrades distinguish a rejected stale version from replay of the exact successful request after a lost acknowledgement. Where a witness only checks final row/tombstone/value and omits sync-event/version/history cardinality, the evidence does not establish broad idempotency. `INV-003.concurrency` is defected under D005: same-method calls can snapshot before either transaction commits, and persisted upserts do not remove a competing transition row.

## Concrete static defects (no execution)

| ID | Requirement | Source finding and effect |
|---|---|---|
| `R2-A02-D001` | `INV-004.retry_idempotency` | `adjustStock` looks up an existing movement group and returns success without comparing product, warehouse, quantity, or a request fingerprint. The witness reuses one operation reference for product A +5 and then product B +7 and expects rejection. The second request is silently discarded while the caller receives success. Source: `app_store_inventory_adjustments_waste.dart:37-53`; witness: `runtime_audit_stock_adjustment_replay_test.dart:184-229`. |
| `R2-A02-D002` | `INV-011.concurrency` | Both overlapping `reviewAutoCorrection` calls can read `isReviewed == false` and build version-2 payloads before awaiting persistence. `_persistBusinessAndSync` commits each payload and allocates a separate sync event; there is no in-transaction compare-and-set/receipt. W11 expects one review event and the first note after `Future.wait`, which the source does not enforce. Source: `app_store_inventory_count_reversal_batches.dart:245-290`, `app_store_persistence_sync_core_outbox.dart:342-378`; witness: `runtime_audit_w11_stock_expiry_test.dart:1499-1529`. |
| `R2-A02-D003` | `PRD-020.retry_idempotency` | Re-sending the identical supplier-price payload increments `version` and `updatedAt` and persists another `update` sync event. W10 repeats the same price before a real cost change but expects only one update event overall. The identical retry therefore adds a durable update effect. The W10 witness also has an independent static inconsistency: its sync-event query expects a `delete` before the test calls either delete method (query at lines 319-323; delete calls at 332 and 337). D003 is based on the actual repeated same-payload service path; that premature delete expectation is not counted as valid proof. Source: `app_store_supplier_insights.dart:281-300,333-366`; witness: `runtime_audit_w10_pricing_test.dart:281-351`. |
| `R2-A02-D004` | `PRD-021.retry_idempotency` | Repeated deletion of an already deleted supplier-price row is not an early return. Every call writes a fresh `deletedAt` and another durable `delete` sync event. The W10 witness calls delete twice but checks only the other supplier's row. Source: `app_store_supplier_insights.dart:394-430`; witness: `runtime_audit_w10_pricing_test.dart:281-351`. |
| `R2-A02-D005` | `INV-003.concurrency` | Both same-method calls can build `nextHistory` from the same pre-transaction cache and distinct transition IDs. Serialized transactions then upsert stale snapshots without deleting the first new transition, allowing two active history heads. W11 expects exactly one head but production has no in-transaction reload or guard. Source: `app_store_pricing_costing_policy.dart:503-545`, `business_sqlite_store_payload_batches.dart:23-65`; witness: `runtime_audit_w11_stock_expiry_test.dart:902-933`. |
| `R2-A02-D006` | `PRD-024.failure_atomicity` | Witness defect: its static source assertion expects an obsolete direct `setString(storageKey, jsonEncode(pages))` implementation. Current product-form code writes a versioned snapshot through `persistPages`; the witness injects failure into `LocalDatabaseService.setString` directly instead of the actual product-form caller. It does not establish application-level failure atomicity on this branch. Witness: `runtime_audit_r17_prd024_quick_grid_failure_atomicity_test.dart:105-113`; source: `products_page_methods_02.dart:758-764`. |

These are static code/test contradictions or concrete missing guards, not runtime findings. No repair was made.

## Rerouting and scope notes

- `INV-002` was corrected from the unrelated costing-policy source to the actual sale-warehouse setter and `BranchSaleWarehouse.select`; the same-value replay is serialized/deduplicated for the host route and its witness checks the resulting sale stock and restart.
- `INV-007` was corrected from the purchase-movements facade to the forwarding path and the actual `reverseWasteLossGroup` implementation. Its witness checks exact stock restoration, journal lines, one reversal movement, and a rejected second reversal.
- `INV-005` now points to the authoritative SQLite edit service. Competing expected-version writes are covered; same-request lost-ack replay remains inconclusive.
- `PRD-003.retry_idempotency` uses the exact stable-ID product-delete replay witness (one tombstone and one event). R1 had routed that witness to unrelated `PRD-012`; `PRD-012.retry_idempotency` remains inconclusive.
- `PRD-006.retry_idempotency` is supported by the exact replacement replay test, which compares event rows and tombstone timestamp across the second call. `INV-010.retry_idempotency` explicitly exercises two concurrent reversals, a sequential replay, one durable reversal/event and restart. `PRD-023.retry_idempotency` explicitly checks accepted print replay across fixture reopen and requires user confirmation before a fresh dispatch.
- WAVE04’s outer title for `PRD-020.normal` is supplier deletion, but the test body contains a separately marked PRD-020-NORMAL block for initial supplier-price persistence, distinct updates, history, preference and deletion effects. R2 uses that block for normal behavior; the same-payload replay event issue is separately defected under D003.
- All 16 A02 WAVE04 route selectors were matched to the current source test title. Paths/ranges and per-case scope are recorded in the CSV.

## Limits and handoff

This is static review only. No runtime result is claimed. The 17 inconclusive cases are unresolved review questions, not accepted behavior. R1 evidence and status are preserved in their original files; the CSV records R1 and R2 status per requirement and why changed cases changed. Central reconciliation is still needed to deduplicate against other architects and decide candidate acceptance.

This independent static review occupied approximately 60 minutes. All 454 assigned case IDs have evidence rows; no case was left unaudited. All execution statuses remain `NOT_RUN`. Checkpoint and final commits use `[skip ci]`; the final branch tip is reported in the handoff after remote verification.
