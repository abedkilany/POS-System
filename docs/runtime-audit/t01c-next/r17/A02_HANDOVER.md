# A02 handover — T01C / R17

## Branch and scope

- Branch: `audit/t01c/next/r17/a02`
- Code and progress head before this handover document: `a3bcd72` (the handover artifact is committed immediately after it).
- Base/plan commit: `c01d2d6bfcadfc00e4d51df84af9733cfa06044f`.
- Assigned: 40 keys (W1 14, W2 13, W3 13). All 40 are reviewed and each has `execution_actual=NOT_RUN`.
- Workers used: three actual Luna 6 High agents (`gpt-6-luna`, reasoning effort `high`). Work was assigned one key per worker at a time and each delivery was reviewed before the next assignment.
- No tests, Analyzer, Build, application, or Actions were run. No PR was opened, no merge to `main` was performed, and the central ledger was not edited.

## Queue record

Full per-key source, witness, selector, hashes, review notes and disposition are in [A02_PROGRESS.csv](A02_PROGRESS.csv).

### W1 (14 keys)

| Key | Requirement | Reviewed disposition | Witness / blocker |
|---|---|---|---|
| `R17-A02-W1-01` | `BAR-002.concurrency` | SOURCE_READY | `test/runtime_audit_r17_a02_barcode_concurrency_test.dart` |
| `R17-A02-W1-02` | `BAR-002.failure_atomicity` | PARTIAL | `test/runtime_audit_r17_a02_barcode_concurrency_test.dart` |
| `R17-A02-W1-03` | `BAR-002.physical_reads_writes` | SOURCE_READY | `test/runtime_audit_r17_a02_barcode_concurrency_test.dart` |
| `R17-A02-W1-04` | `BAR-002.restart` | SOURCE_READY | `test/runtime_audit_r17_a02_barcode_concurrency_test.dart` |
| `R17-A02-W1-05` | `BAR-002.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_a02_barcode_concurrency_test.dart` |
| `R17-A02-W1-06` | `BAR-003.failure_atomicity` | SOURCE_READY | `test/runtime_audit_r17_a02_barcode_concurrency_test.dart;docs/runtime-audit/t01c-next/r17/A02_W1_BAR003_PATCH_REQUEST.md` |
| `R17-A02-W1-07` | `BAR-004.concurrency` | SOURCE_READY | `test/runtime_audit_r17_a02_barcode_generator_concurrency_test.dart` |
| `R17-A02-W1-08` | `INV-019.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_a02_single_transfer_retry_scope_test.dart;test/runtime_audit_r17_inv018_transfer_replay_test.dart` |
| `R17-A02-W1-09` | `INV-025.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_a02_warehouse_inventory_print_retry_test.dart;test/runtime_audit_R12_A06_W2_inventory_print_idempotency_test.dart` |
| `R17-A02-W1-10` | `MFG-002.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_a02_bom_update_retry_test.dart;test/runtime_audit_w13_manufacturing_test.dart` |
| `R17-A02-W1-11` | `MFG-006.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_a02_open_order_retry_test.dart;test/runtime_audit_w13_manufacturing_test.dart` |
| `R17-A02-W1-12` | `PUR-001.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_a02_purchase_create_retry_test.dart;test/runtime_audit_r17_pur001_purchase_dialog_intent_test.dart` |
| `R17-A02-W1-13` | `PUR-004.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_a02_purchase_create_retry_test.dart` |
| `R17-A02-W1-14` | `PUR-005.concurrency` | SOURCE_READY | `test/runtime_audit_r17_a02_purchase_receive_concurrency_test.dart` |

### W2 (13 keys)

| Key | Requirement | Reviewed disposition | Witness / blocker |
|---|---|---|---|
| `R17-A02-W2-01` | `AUX-015.reversal` | SOURCE_READY | `test/runtime_audit_r17_a02_aux015_reversal_test.dart` |
| `R17-A02-W2-02` | `AUX-015.sync` | PARTIAL | `test/runtime_audit_r17_a02_aux015_reversal_test.dart` |
| `R17-A02-W2-03` | `PRD-001.failure_atomicity` | PARTIAL | `test/runtime_audit_sync_outbox_durability_test.dart` |
| `R17-A02-W2-04` | `PRD-001.retry_idempotency` | SOURCE_READY | `test/runtime_audit_sync_outbox_durability_test.dart` |
| `R17-A02-W2-05` | `PRD-007.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_a02_brand_retry_test.dart` |
| `R17-A02-W2-06` | `PRD-012.failure_atomicity` | SOURCE_READY | `test/runtime_audit_r17_a02_unit_replace_failure_test.dart` |
| `R17-A02-W2-07` | `PRD-015.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_a02_bulk_price_retry_test.dart` |
| `R17-A02-W2-08` | `PRD-020.concurrency` | SOURCE_READY | `test/runtime_audit_r17_a02_supplier_price_concurrency_test.dart` |
| `R17-A02-W2-09` | `PRD-020.failure_atomicity` | SOURCE_READY | `test/runtime_audit_r17_a02_supplier_price_failure_atomicity_test.dart` |
| `R17-A02-W2-10` | `PUR-012.concurrency` | SOURCE_READY | `test/runtime_audit_purchase_return_refund_race_test.dart` |
| `R17-A02-W2-11` | `PUR-012.retry_idempotency` | SOURCE_READY | `test/runtime_audit_purchase_return_refund_race_test.dart` |
| `R17-A02-W2-12` | `PUR-014.calculation` | SOURCE_READY | `test/runtime_audit_r17_a02_purchase_pdf_calculation_test.dart` |
| `R17-A02-W2-13` | `PUR-014.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_a02_purchase_pdf_dispatch_test.dart` |

### W3 (13 keys)

| Key | Requirement | Reviewed disposition | Witness / blocker |
|---|---|---|---|
| `R17-A02-W3-01` | `INV-002.failure_atomicity` | SOURCE_READY | `test/runtime_audit_r17_inv002_sale_warehouse_failure_atomicity_test.dart` |
| `R17-A02-W3-02` | `INV-002.sync` | BLOCKED | `docs/runtime-audit/t01c-next/r17/A02_W3_02_BLOCKER.md` |
| `R17-A02-W3-03` | `INV-003.invalid_boundary` | SOURCE_READY | `test/costing_method_transition_contract_test.dart` |
| `R17-A02-W3-04` | `INV-007.failure_atomicity` | SOURCE_READY | `test/runtime_audit_r17_inv007_waste_reversal_failure_test.dart` |
| `R17-A02-W3-05` | `INV-008.retry_idempotency` | BLOCKED | `docs/runtime-audit/t01c-next/r17/A02_W3_05_BLOCKER.md` |
| `R17-A02-W3-06` | `INV-009.retry_idempotency` | BLOCKED | `docs/runtime-audit/t01c-next/r17/A02_W3_06_BLOCKER.md` |
| `R17-A02-W3-07` | `INV-011.failure_atomicity` | SOURCE_READY | `test/runtime_audit_r17_inv011_review_failure_atomicity_test.dart` |
| `R17-A02-W3-08` | `INV-018.retry_idempotency` | SOURCE_READY | `test/runtime_audit_r17_inv018_transfer_replay_test.dart` |
| `R17-A02-W3-09` | `PRD-016.failure_atomicity` | SOURCE_READY | `test/runtime_audit_r17_prd016_price_override_failure_test.dart` |
| `R17-A02-W3-10` | `PRD-017.failure_atomicity` | SOURCE_READY | `test/runtime_audit_r17_prd017_price_override_remove_failure_test.dart` |
| `R17-A02-W3-11` | `PRD-021.failure_atomicity` | SOURCE_READY | `test/runtime_audit_r17_prd021_supplier_price_delete_failure_test.dart` |
| `R17-A02-W3-12` | `PRD-023.retry_idempotency` | BLOCKED | `docs/runtime-audit/t01c-next/r17/A02_W3_12_BLOCKER.md` |
| `R17-A02-W3-13` | `PRD-024.failure_atomicity` | SOURCE_READY | `test/runtime_audit_r17_prd024_quick_grid_failure_atomicity_test.dart` |

## Remaining limits and exact resume points

All worker queues are exhausted. No test execution is authorized by the campaign plan. The following cases need owner action or retain a documented gap before central disposition:

### `R17-A02-W1-02` — `BAR-002.failure_atomicity` (PARTIAL)

Rejected platform dispatch witness reads back preferences, logo removal and generated PDF; confirms persisted settings before external output, not atomic rollback across file/prefs/spooler. NOT_RUN.

Progress record: `test/runtime_audit_r17_a02_barcode_concurrency_test.dart`; selector `AUD-T01C-R17-A02-BAR002-FA-01`. Resume from this owner decision or gap resolution, then update only the A02 progress artifact and request central review.

### `R17-A02-W2-02` — `AUX-015.sync` (PARTIAL)

Receiver state and durable ACK checked; outbox crash gap explicitly documented; manufacturing batch receiver path still needs handover. NOT_RUN.

Progress record: `test/runtime_audit_r17_a02_aux015_reversal_test.dart`; selector `AUD-T01C-R17-A02-AUX015-SYNC`. Resume from this owner decision or gap resolution, then update only the A02 progress artifact and request central review.

### `R17-A02-W2-03` — `PRD-001.failure_atomicity` (PARTIAL)

Event-write failure rolls back cache/SQLite/outbox and retry records one event; derived price/cost/history saves still follow later. NOT_RUN.

Progress record: `test/runtime_audit_sync_outbox_durability_test.dart`; selector `AUD-T01C-R17-A02-PRD001-FA-01`. Resume from this owner decision or gap resolution, then update only the A02 progress artifact and request central review.

### `R17-A02-W3-02` — `INV-002.sync` (BLOCKED)

Owner decision needed for sync authority, event identity/payload, branch scope, receiving-device update path and ACK/replay. No schema invented. NOT_RUN.

Progress record: `docs/runtime-audit/t01c-next/r17/A02_W3_02_BLOCKER.md`; selector `AUD-T01C-R17-INV002-SYNC-01`. Resume from this owner decision or gap resolution, then update only the A02 progress artifact and request central review.

### `R17-A02-W3-05` — `INV-008.retry_idempotency` (BLOCKED)

Owner must decide no-op vs distinct audited transition and stable request identity/replay receipt. NOT_RUN.

Progress record: `docs/runtime-audit/t01c-next/r17/A02_W3_05_BLOCKER.md`; selector `—`. Resume from this owner decision or gap resolution, then update only the A02 progress artifact and request central review.

### `R17-A02-W3-06` — `INV-009.retry_idempotency` (BLOCKED)

Timestamp-based operation IDs and no UI request ID do not identify a same-intent retry; owner contract required. NOT_RUN.

Progress record: `docs/runtime-audit/t01c-next/r17/A02_W3_06_BLOCKER.md`; selector `—`. Resume from this owner decision or gap resolution, then update only the A02 progress artifact and request central review.

### `R17-A02-W3-12` — `PRD-023.retry_idempotency` (BLOCKED)

Source distinguishes pre-dispatch exits from native output uncertainty and partial copies; same-intent replay vs deliberate reprint needs owner printer/spool contract. NOT_RUN.

Progress record: `docs/runtime-audit/t01c-next/r17/A02_W3_12_BLOCKER.md`; selector `AUD-T01C-R17-PRD023-RETRY-01`. Resume from this owner decision or gap resolution, then update only the A02 progress artifact and request central review.

## Central review boundary

The dispositions above are A02 worker review proposals backed by source and authored witnesses. Central review remains responsible for adjudicating each indexed axis and reconciling the ledger. No witness is claimed to have passed.
