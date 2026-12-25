# M02-W2 continuation 29

**Prior head:** `cac8bae1035c563d7e5dd9a7db69066b8da873e1`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## PRD-007.retry_idempotency remains PARTIAL

`addOrUpdateBrand` accepts an existing brand ID, calls `_addOrUpdateCatalogItem`, records a brand sync event, and saves the brand and sync state (`lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:230-251`). The shared upsert helper excludes the same ID from duplicate-name rejection, then replaces the existing row with a freshly synchronized item (`:278-304`). There is no request identity or unchanged-value early return, so repeated same-ID intent can revisit the update/event path.

The existing `test/runtime_audit_product_catalog_test.dart:27-96` creates a brand and performs one rename with cross-module propagation; it does not replay the same create/rename intent or assert persistent brand row and event cardinality after replay. No idempotency claim is made from the implementation structure alone. The W2 row remains `PARTIAL` / `NOT_RUN` pending a same-identity replay witness with exact row cardinality, final payload and sync-event side effects, plus independent review.
