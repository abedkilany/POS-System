# M02-W2 continuation 156

**Prior head:** `10fba87bfa3a36b6f5b10fb29224d1b54e6410ee`.

**Agent configuration:** launched with `gpt-6-luna` / `high`; no independent runtime readback is exposed.

**Execution:** added a sequential replay candidate and performed structural checks only. No test, analyzer, build, application, or Actions execution. `INV-009.retry_idempotency` remains MISSING / NOT_RUN pending independent review.

## INV-009 repeated expiry batch adjustment

`test/runtime_audit_t01c_m02_w2_expiry_adjust_retry_test.dart` creates an active batch with five units, then sends the same one-unit expiry disposal twice. It checks the two durable inventory-loss movements, distinct generated idempotency keys, two movement sync events, and the resulting stock quantity of three. The owner generates `operationId` from the current microsecond timestamp at `lib/data/app_store_inventory_count_reversal_batches.dart:366-406`, then uses that generated identity for the movement and accounting reference; callers cannot supply a stable replay key. This complements the older concurrent race case with a sequential same-intent replay result. It characterizes duplicate effects, not safe retry behavior.

## Structural checks

- `git diff --check` passed.
- Evidence JSON parses and marks the candidate NOT_RUN.
- The requirement remains open pending independent review.
