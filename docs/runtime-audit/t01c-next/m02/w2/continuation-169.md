# M02-W2 continuation 169

**Prior head:** `38d31990221a98597bb04a7b6442ac991882eeef`.

**Execution:** completed key-specific static reviews and strengthened existing W14/W2 candidates for the eight shared-candidate gaps. No test, analyzer, build, app, runtime, or Actions execution. All eight remain PARTIAL / NOT_RUN; no acceptance is claimed.

## W14 financial/profile candidates

- **`SET-004.concurrency`:** The existing grouped test calls `updateStoreProfile` concurrently with complete profiles that differ in legal details and financial configuration, reloads the AppStore profile, and checks that the projection is one whole writer snapshot (`test/runtime_audit_w14_store_currency_test.dart:546-607`). It now directly reads `settings.store_profile_v5` and compares the normalized durable profile with the reloaded projection. No controlled interleaving barrier or owner-defined winner is present; the row stays PARTIAL.
- **`SET-022.concurrency`:** The same grouped test carries invoice-currency and document-numbering values on one writer and the initial values on the other, and now checks the direct durable row against the reloaded profile. It does not establish a deterministic interleaving or linearization rule; the row stays PARTIAL.
- **`SET-022.invalid_boundary`:** Added `AUD-T01C-W14-SET-022-I-02` in the same test file at `:660-694`. The candidate writes unsupported base/product/invoice/payment currency strings to the persisted profile row and compatibility mirror, reloads through AppStore, asserts normalized runtime currencies are USD, and verifies the malformed durable strings remain. It covers malformed persisted settings through the runtime owner, not malformed interactive UI entry or repair persistence; the row stays PARTIAL.
- **`SET-022.failure_atomicity`:** The existing group failure candidate at `test/runtime_audit_w14_store_currency_test.dart:1099-1175` attempts `defaultSaleInvoiceCurrency=LBP` while a SQLite trigger rejects the profile row. The continuation 147 correction records the cached/event/pending attempted value, unchanged durable preimage, and reload result. This is split-failure evidence and does not show rollback; the row stays PARTIAL.

The profile owner is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`; its update mutates cache and records an event before awaiting persistence. The shared profile tests remain unrun and do not establish a deterministic overlap schedule.

## Barcode-label candidates

The prior W10 locators in the central requirements for `test/runtime_audit_w10_barcode_test.dart` are absent from the pinned checkout. The existing W2 widget candidate now supplies a controlled `PrintingPlatform` seam at `test/runtime_audit_t01c_m02_w2_barcode_print_replay_test.dart:89-201` and a held overlap seam at `:204-280`.

- **`BAR-002.physical_reads_writes`:** The replay candidate reads exact persisted product id/name/code/barcode before dispatch, after the rejected platform result, and after the next dispatch. It verifies the real `BarcodeLabelsPage` route reaches `Printing.layoutPdf`; only a PDF header is asserted, so semantic linkage from the persisted row to rendered label content remains unproved.
- **`BAR-002.failure_atomicity`:** First platform result is `false`. The route saves preferences and logo state before print dispatch (`lib/features/barcode/barcode_labels_page.dart:186-219,275-307`) and does not check a print receipt or compensate saved preferences. The candidate checks persisted production date and unchanged product source state after rejection. There is no approved failure/compensation contract; this remains a negative characterization.
- **`BAR-002.restart`:** After the rejected attempt, a newly mounted `BarcodeLabelsPage` reads the saved production date into a new print-options dialog. This exercises page reconstruction over preference storage; it does not recreate the process or inspect logo-file restoration.
- **`BAR-002.concurrency`:** Added `AUD-T01C-M02-W2-BAR-002-C-01`; two independent rendered BarcodeLabelsPage instances submit the same product while the platform seam holds both jobs. The candidate expects two simultaneously active layout jobs and checks the durable product fields remain unchanged. This records overlap and separate state scope; it does not define print ordering/deduplication policy or assert semantic PDF contents.

The route builds `BarcodeLabelItem`s from the page's owner-backed product projection, saves options, then dispatches `Printing.layoutPdf` (`lib/features/barcode/barcode_labels_page.dart:186-219`). None of these observations is runtime evidence or acceptance.

## Structural checks

- `git diff --check` passed.
- `evidence.json` parses as JSON and now has distinct candidate/source entries for these eight requirement keys.
- No test or runtime execution.

Exact file hashes and the final test revision are recorded in continuation 170.
