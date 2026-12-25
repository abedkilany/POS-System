# M02-W2 continuation 80

**Prior head:** `5dd179534010e629284941a85bea9736cdd4b9f3`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review only. No test, analyzer, build, application, or runtime execution. `PRD-019.calculation` remains PARTIAL / NOT_RUN.

## PRD-019.calculation fixture discrimination review

The test (`test/runtime_audit_product_catalog_test.dart:248-321`) independently queries SQLite for quantity and carrying value, then checks the snapshot's current unit cost against `carrying_value / quantity`. However, the fixture seeds one stock batch with quantity 4, the source batch unit cost is 7, and the product reference cost is also 7 (`:250-265`, `:292-310`). The asserted result is 7 under all of these alternatives: weighted carrying cost, single-batch cost, or reference fallback. Thus the arithmetic query is independent, but this fixture does not distinguish the weighted calculation from the fallback or single-cost paths.

The owner computes `max(0, carryingValue) / quantity` (`lib/data/app_store_pricing_costing_policy.dart:146-160`). A discriminating fixture would need multiple batches at different unit costs (or a deliberately divergent reference cost) and a hand-derived weighted expectation. The current row remains PARTIAL; no test was run or modified.
