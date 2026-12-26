# INV-002.failure_atomicity — manager acceptance review 01

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at baseline `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`.
- **Manager disposition:** eligible to submit as `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`, limited to a failed `setSaleWarehouseId` settings write.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. This is a static route and assertion review; central ledger remains unchanged.

## Evidence verified

- Owner method at production revision `02b8cef554d2caf26b485b6813e366963d97ee49`: `setSaleWarehouseId` in `lib/data/app_store_core_loading.dart:543-566`. It requires settings permission and awaits persistence before notifying listeners; there is no earlier in-memory selection mutation. The SQLite save path writes the typed settings row and compatibility mirror in `lib/core/storage/sqlite/business_sqlite_store_purchase_reports.dart:809-832`.
- Candidate revision `796503ea2a6bc99a372256e343de43852cfee383`; file `test/runtime_audit_t01c_m02_w3_sale_warehouse_failure_test.dart`; selector `AUD-T01C-M02-W3-INV-002-FA-01 failed sale warehouse setting write preserves preimage`; lines `11-75`; full-file SHA-256 `6bb0cb447c90dacf77a7687137b6c84e3f39c625afa39da3e7870b8651929951`.
- The isolated Phase 5 SQLite fixture seeds a known sale-warehouse value through the owner route, then a temporary trigger aborts the exact generated settings key's next INSERT. After the setter rejects, the candidate checks the getter, typed `settings` row, and `local_key_values` compatibility mirror all retain the prior value.

## Scope

The witness covers only the failed scalar setting persistence boundary. It does not claim concurrency behavior or synchronization behavior. Exact route, injected failure, and independent persisted mirrors align with the indexed failure-atomicity obligation; the candidate remains unexecuted.
