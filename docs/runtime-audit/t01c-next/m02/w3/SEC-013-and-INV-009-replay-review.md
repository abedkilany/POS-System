# Replay boundary reviews: SEC-013 and INV-009

Reviewed W1 commit `3369dbe683f43b305de29c3fabd506e9a799945e` and W2 commit `1de9a71bb45a06129c41511d2430d2c372750946` statically. No runtime/test execution; statuses remain `NOT_RUN`.

## SEC-013.retry_idempotency — MISSING / NOT_RUN

The W1 delta captures headers and verifies no idempotency/request header is sent. This matches `AccountAuthService.register`, which posts the normalized body and has no request identity. Two identical requests receive a fixed mocked successful response and produce a local owner/cache result. The mock has no remote account ledger or duplicate prevention; this cannot establish remote registration replay behavior. Keep MISSING / NOT_RUN.

Refs: `lib/core/services/account_auth_service.dart:395-413`; W1 test `test/runtime_audit_t01c_m02_w1_registration_retry_idempotency_test.dart:15-112`.

## INV-009.retry_idempotency — MISSING / NOT_RUN

The W2 test repeats identical `adjustExpiryBatchStock` calls, observes two stock movements with distinct generated idempotency keys, stock quantity reduced by two, and two `adjust_batch` sync events. The source creates the operation identity from local time and batch ID; callers cannot provide stable replay identity. This is duplicate-effect evidence without a safe retry contract.

The W3 branch already has a sequential same-input candidate for this row at `test/runtime_audit_w11_stock_expiry_test.dart:1264-1353` with a 2 ms separation and distinct movements. W2 adds event-row coverage, but its new separate test duplicates the same case. Avoid importing both declarations; fold the outbox assertion into whichever single candidate is retained. Keep MISSING / NOT_RUN.

Refs: `lib/data/app_store_inventory_count_reversal_batches.dart:366-406,415-475`; W2 test `test/runtime_audit_t01c_m02_w2_expiry_adjust_retry_test.dart:12-92`.
