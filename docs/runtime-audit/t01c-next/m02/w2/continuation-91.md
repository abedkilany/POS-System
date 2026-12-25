# M02-W2 continuation 91

**Prior head:** `455c00e66121164fc99b294e26d07869897958b6`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review and structural checks only. No test, analyzer, build, application, or runtime execution. `PRD-017.failure_atomicity` remains PARTIAL / NOT_RUN.

## PRD-017.failure_atomicity injected boundary

Added `AUD-T01C-M02-W2-PRD-017-FA-01` at `test/runtime_audit_pricing_test.dart:101-146`. It creates a product with a retail base price, installs a trigger that rejects insertion of that product's LBP override, and invokes `setProductPriceOverride`. After the expected persistence exception, it asserts the in-memory override is active with amount 900000 while a direct `BusinessSqliteStore.readProductPriceOverrides` query finds no durable row for that product/currency.

The owner appends/replaces `_productPriceOverrides` before awaiting the durable upsert (`lib/data/app_store_pricing_costing.dart:520-559`). The independent reader selects the typed `product_price_overrides` table (`lib/core/storage/sqlite/business_sqlite_store_entity_readers.dart:291-304`). The candidate characterizes cache/storage divergence, not successful rollback or an approved atomicity result. It remains PARTIAL / NOT_RUN pending independent review.
