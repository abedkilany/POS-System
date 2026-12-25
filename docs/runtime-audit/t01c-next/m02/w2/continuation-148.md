# M02-W2 continuation 148

**Prior head:** `d96cb6abc223a965bb055d13499cdc71ad6b4e2c` (the architect CSV confirms this distinct row remains open).

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** strengthened an unrun durable cross-module postimage; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-004.cross_module` remains PARTIAL / NOT_RUN.

## SET-004 legal profile to durable sale snapshot

The candidate updates the legal profile, posts a sale, then changes the live profile. It now independently reads `sales.posted_snapshot_json` for the sale and checks frozen legal name, trade name, logo filename, document invoice prefix, and invoice currency (`test/runtime_audit_w14_store_currency_test.dart:690-760`). This extends the existing in-memory frozen snapshot assertions to the persisted sale consumer; remains PARTIAL / NOT_RUN pending independent review.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
