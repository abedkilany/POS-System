# M02 architect delivery checkpoint

Base branch: `audit/t01c/next/architect-delivery`

Base commit: `cd777be4f72ff52064c5c1b230ab7a16f04b9c5a`

Delivery branch: `audit/t01c/next/arch-m02-r2`

## Scope and disposition

The review used only rows with `tracking_manager=M02` in the base `requirements.csv`. The starting scope is 126 open requirement/axis pairs: 82 `PARTIAL`, 26 `MISSING`, and 18 `BLOCKED`. Three lane reviews cover all 126 keys: [settings, security, products, and barcode](M02-SET-SEC-PRD-BAR.md), [inventory, cost, and accounting](M02-inventory-cost-review.md), and [manufacturing](M02-MFG.md).

No row is proposed for acceptance by this delivery. The inspected regression tests are `NOT_RUN`, and several assert a successful rollback that conflicts with the source mutation order. Other rows need an owner-approved request identity, transport/receiver contract, or recovery/reversal policy. The findings below are evidence and correction proposals only; the central ledger was not changed.

## Archived witness review

The base checkout did not contain every test path recorded in the open rows. I fetched the listed old M02 refs for read-only inspection only; no old worker was resumed. These archived candidates strengthen defect or behavior descriptions, but none was executed or used to promote a status:

| Requirement | Archived source and direct observation | Disposition |
| --- | --- | --- |
| `PRD-007.retry_idempotency` | `66cb75682bdf70116e694d0a5e1ed1f03d96a383:test/runtime_audit_t01c_m02_w2_brand_replay_test.dart:13-65` repeats the same brand call, expects one durable row, and expects two sync effects (`create`, `update`). | Candidate documents current side effects; it does not prove one idempotent sync effect. Keep open. |
| `BAR-002.retry_idempotency` | `4cec6035c0abbbf4ab051336309a711c424b2c1d:test/runtime_audit_t01c_m02_w2_barcode_print_replay_test.dart:55-129` captures a platform rejection then repeats the same print intent and expects a second layout dispatch. | Candidate shows retry dispatch behavior, not deduplication or a stable print receipt. Keep open. |
| `INV-013.failure_atomicity` | `5474dab379d7fa724ba88f104373562ec84f4aec:test/runtime_audit_t01c_m02_w1_inventory_count_write_retry_recovery_test.dart:13-99` injects a count-line write failure, expects cached quantity 6 while durable SQLite remains uncounted, then retries and persists it. | Concrete failure split and recovery behavior; not atomicity. Keep partial pending a fix or approved contract. |
| `INV-017.failure_atomicity` | `082a41fd48e8ee83d85051bbe3a3e0b623811aa3:test/runtime_audit_t01c_m02_w3_inventory_count_cancel_failure_atomicity_test.dart:13-55` expects the visible session cancelled while the durable row remains open after injected failure. | Concrete failure split; not atomicity. Keep partial pending a fix or approved contract. |
| `SET-002/003/004/005/006/007/008/020/022.failure_atomicity` | `dc015c3112b3f4bc8c9a7420fe483de9cec566f9:test/runtime_audit_w14_store_currency_test.dart:855-910` expects the profile cache and sync state unchanged after an injected settings write failure. Source order in `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357` changes the profile and queues sync before awaiting `_saveDirty`. | The unrun expectation is contradicted by source order. Keep all nine open. |

## Defects and decisions

Source review found real implementation concerns that cannot be closed by the existing unrun assertions:

- `MFG-006.failure_atomicity`: the live order projection and sync queue change before its SQLite transaction (`lib/data/app_store_manufacturing_order_lifecycle.dart:62-82`).
- `INV-008.retry_idempotency`, `INV-009.retry_idempotency`, and `INV-019.retry_idempotency`: the write paths split batch status from sync or mint a new timestamp-derived operation ID per call.
- Inventory count create/update/reset/cancel paths mutate in-memory state before persistence (`lib/data/app_store_inventory.dart:16-149,225-245`). Archived INV-013/017 candidates expose specific cache/SQLite divergence cases.
- Settings profile updates mutate cache and enqueue sync before durable save. Barcode feedback writes three settings values sequentially (`lib/core/services/barcode_feedback_service.dart:71-78`).
- Product update with opening stock crosses the product write and stock movement paths; one witness does not establish their joint cost/stock atomicity.

Functional or contract decisions remain separate from these defects: define stable replay identity for profile, user, waste, BOM, and manufacturing-order create/update operations; define the owner-approved transport receipt/sync boundary; decide whether cost normalization and legacy-stock retirement need inverse operations or an approved recovery procedure; and define the supported stale-draft boundary for `INV-031.invalid_boundary`.

## Execution and ledger record

No test, analyzer, build, application, or GitHub Action was run. No application source or central audit ledger was changed. The evidence was reviewed statically, including exact source and archived witness locations. All execution states remain `NOT_RUN`. T01c remains open. The lane notes identify the source-backed findings and exact remaining questions for later authorized reconciliation.
