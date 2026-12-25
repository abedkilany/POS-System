# M02-W2 continuation 41

**Prior head:** `1acdcb46a74997abe592187157fa59afe737eb3f`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** candidate remains `NOT_RUN`; no application source changed. Structural CSV/JSON validation and `git diff --check` only; no test, analyzer, build, or app execution.

## PRD-020.failure_atomicity candidate

Added `test/runtime_audit_t01c_m02_w2_supplier_price_failure_atomicity_test.dart:12-85`. It seeds one supplier price at cost 2, installs a trigger rejecting the public owner’s subsequent `INSERT OR REPLACE` of that exact typed row, then attempts a cost update to 2.5. The candidate compares the in-memory price, direct durable row cost/version/history, and direct durable update-event count. This is a concrete split-state failure finding, not proof of successful atomicity; the row stays `PARTIAL` / `NOT_RUN` pending independent review or approved failure semantics.

The owner changes cached price/history/version and records the sync change before awaiting `_saveDirty` (`lib/data/app_store_supplier_insights.dart:305-331`). The SQLite hot path persists typed rows (`lib/data/app_store_persistence_sync_core_dirty_writes.dart:391-397,418-421`) and sync rows/queue in the same awaited write batch (`:463-479`). Typed row persistence uses `INSERT OR REPLACE` (`lib/core/storage/sqlite/business_sqlite_store_entity_upserts.dart:51-54`), so the deterministic trigger is `BEFORE INSERT` on the exact `supplier_product_prices.id`.
