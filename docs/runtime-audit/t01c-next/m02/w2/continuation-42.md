# M02-W2 continuation 42

**Prior head:** `7148c228e6e691be5e7f0588c8b8f71fa723a098`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** review/test authoring only; all candidates remain `NOT_RUN`. Structural checks only; no test, analyzer, build, or app execution.

## Independent source review: W3 INV-009.calculation at `339b9b6602c5fe75515b50b374fc9b1116aeadbc`

Reviewed `test/runtime_audit_w11_stock_expiry_test.dart:1727-1810` against `lib/data/app_store_inventory_count_reversal_batches.dart:366-508` and `lib/core/services/accounting_service_inventory_mutations.dart:256-320`. No axis-specific gap found: the candidate directly establishes batch unit cost 4, applies quantity delta 2, checks durable batch balance 7, and checks the persisted movement at quantity 2/unit cost 4 plus two posted journal lines totaling 8 debit and 8 credit. The fixture-derived 2 × 4 amount is observed in the accounting receiver. Recommend architect acceptance for INV-009.calculation. W3 ledger untouched; evidence remains NOT_RUN.

## INV-031.normal W2 candidate

Strengthened `test/runtime_audit_w12_traceability_test.dart:585-598`. Through the rendered transfer page, selecting the seeded product shows one draft line and the expected total. Before submission, the candidate now directly checks zero durable transfer-order rows and unchanged source warehouse stock of five. The route adds the line in memory (`lib/features/inventory/warehouse_transfer_page.dart:120-138`, product row callback `:459-460`). The candidate closes the normal draft-add observation without claiming a posted transfer. Row remains PARTIAL / NOT_RUN pending independent review.
