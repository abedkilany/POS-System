# M02-W2 continuation 97

**Prior head:** `99550aa23019aa19d0c3144873c665fd594a4930`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source review and structural checks only. No test, analyzer, build, application, or runtime execution. `PRD-002.calculation` remains PARTIAL / NOT_RUN.

## PRD-002.calculation exact calculation gap

The product dialog `_save` parses original price and cost, reads `usdToLbpRate`, converts both through `toUsdReferencePrice`, and builds `Product` with original value, currency, USD value and captured rate (`lib/features/products/products_page_methods_03.dart:107-166`). Sale-unit drafts have their own conversion logic and persistence path (`:207-261`). The owning create/edit route is gated and modal-driven (`lib/features/products/products_page_methods_02.dart:567-604`). Existing W2 behavioral cases call catalog owners directly; the later product-page cases only inspect source text (`test/runtime_audit_product_catalog_test.dart:568-620`), and pricing tests exercise separate pricing owners (`test/runtime_audit_pricing_test.dart:1-190`).

There is no W2 behavioral witness deriving entered values through the actual ProductDialog form and asserting the converted product fields, exchange-rate capture or sale-unit values. Keep the row PARTIAL; no UI calculation result is inferred from direct owner tests.
