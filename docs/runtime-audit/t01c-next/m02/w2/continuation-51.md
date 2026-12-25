# M02-W2 continuation 51

**Prior head:** `be173a019bb8571c2d05cc737a59c579f5f9c64e`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** candidate remains `NOT_RUN`; structural CSV/JSON validation and `git diff --check` only. No test, analyzer, build, or app execution.

## PRD-020.calculation W2 candidate

Strengthened the existing supplier-price update case in `test/runtime_audit_product_catalog_test.dart:368-427`. It updates one supplier’s cost from 2 to 2.5 and then 3, already checks the in-memory history steps, and now directly queries the typed `supplier_product_prices` row. The added assertions require durable final cost 3, version 3, and history old/new values exactly 2→2.5 and 2.5→3.

The owner computes the history transition when the previous cost differs (`lib/data/app_store_supplier_insights.dart:246-265`) and persists the typed row (`:305-331`). The independent row reader maps SQLite columns including `cost` and `price_history_json` (`lib/core/storage/sqlite/business_sqlite_store_entity_readers.dart:373-400`). This is a numeric supplier-price/history witness; row remains PARTIAL / NOT_RUN pending independent review.
