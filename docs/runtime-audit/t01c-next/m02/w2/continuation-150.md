# M02-W2 continuation 150

**Prior head:** `207c9390f253d9ae8b1d4cef6f81b43e57c64356` (the architect CSV confirms this distinct row remains open).

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** mapped the corrected unrun profile failure witness to the financial default axis; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-022.failure_atomicity` remains PARTIAL / NOT_RUN.

## SET-022 default sale currency failure postimage

The corrected profile failure witness stages `defaultSaleInvoiceCurrency=LBP`, then rejects the durable profile settings write. Cache and the durable event/pending payload retain the attempted LBP default; both profile rows remain at preimages; after reload the runtime profile returns to the durable prior value (`test/runtime_audit_w14_store_currency_test.dart:983-1160`). This is a scoped failure split for the financial default field, not a passing atomicity result.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
