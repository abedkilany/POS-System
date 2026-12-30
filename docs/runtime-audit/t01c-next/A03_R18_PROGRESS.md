# R18-A03 progress — owned recovery and replay axes

Source base: `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`  
Branch: `audit/t01c/r18/a03`  
Execution: `NOT_RUN` (no test, Analyzer, Build, app, or Actions execution)

## AUX-004 cleanup of expired soft-deleted rows

The R17 cleanup path removed eligible records from AppStore lists and rebuilt caches, then saved only sync state. The typed SQLite entity rows were left in place. A late sync-state failure also left the runtime list pruned while SQLite still held the tombstone.

The R18 source change deletes only eligible IDs from their typed SQLite tables and persists sync state inside the same Drift transaction. On persistence failure, the transaction rolls back and AppStore restores the in-memory list preimage before rethrowing. Legacy and web stores write only changed collections before saving sync metadata; those stores do not expose a multi-key transaction, so their durable multi-key failure atomicity remains limited to their backing provider. Cleanup retains its existing eligibility checks: retention, pending sync, and product references.

Source-only witnesses were updated for physical row removal, rollback on injected sync-sequence failure, restart persistence, and in-process refresh. They remain `NOT_RUN`.

## AUX-073 product-cost normalization reversal

The startup normalization still removes duplicate active `product_costs` rows transactionally and creates a partial unique index. It has no approved archive schema, original-row provenance, restore action, or verified pre-migration backup caller. D09 authorizes forward recovery or a verified backup restore for irreversible cost migration, but the available source has neither. No destructive behavior was changed; reversal remains open pending an attributable recovery contract.

## SYS-036 generic SQL retry idempotency

`DatabaseSqlEditorService.runScript` executes all statements in one SQLite transaction, so a failed later statement rolls back earlier script writes. A successful replay is a new execution: for example, replaying `UPDATE ... SET counter = counter + 1` applies the increment again. The generic SQL route has no stable intent/request ID, durable execution receipt, or ambiguity reconciliation; identical SQL can also represent a separately intended operation. No generic deduplication or exactly-once claim is supportable from the current API. The retry axis remains open pending an owner-approved request identity and recovery/receipt contract that preserves intentional repeats.

## Evidence limits

All source review and tests authored here are static. No runtime observations or PASS results are claimed. Re-run the focused witnesses only in a later explicitly authorized verification pass.
