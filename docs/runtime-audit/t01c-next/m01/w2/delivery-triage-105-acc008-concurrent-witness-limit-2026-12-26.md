# M01-W2 ACC-008 retry witness limit — 2026-12-26

`ACC-008.retry_idempotency` remains `PARTIAL / AXIS_NOT_INDEPENDENTLY_CERTIFIED`, execution `NOT_RUN`, with no accepted case.

Pinned source revision: `02b8cef554d2caf26b485b6813e366963d97ee49`.

- Owner `lib/core/services/accounting_service_cash_transfers.dart:45-61` issues a plain `INSERT` of the cash-location row inside the transaction and has no duplicate lookup or conflict handling around it.
- Schema `lib/core/storage/sqlite/ventio_drift_database_methods_05.dart:367` declares a unique partial index for active `cash_locations.code`.
- Candidate `test/runtime_audit_w04_cash_cheque_behavior_test.dart`, pinned revision `dc015c3112b3f4bc8c9a7420fe483de9cec566f9`, SHA-256 `5b0f4455311660580f78fc07952a7471818d0657f07b061facd2529cb576d081`, selector `concurrent cash location retries with one code leave one location` at line 786, invokes two identical-code creations through uncaught `Future.wait` and then checks row count one.

The unique index and plain insert mean the second simultaneous insert conflicts unless the database call is made idempotent elsewhere; no such handling appears in this owner route. Because this test was not run, report only the static mismatch: its single-row assertion does not establish that both operations resolve or that replay is supported. Do not accept this witness as closure. Keep the current status/category until the intended duplicate-code outcome and exact replay contract are established.
