# INV-027.concurrency and PRD-025.sync — manager acceptance review 01

Central baseline is `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`; both rows remain `PARTIAL / UNRESOLVED / NOT_RUN`. Manager review finds both exact candidates eligible to submit as scoped direct witnesses. Neither test was run; no analyzer, build, app, runtime, or Actions execution occurred. Central ledger remains unchanged.

## INV-027.concurrency — `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`

- **Indexed route:** actual expiry batch CSV export button in `lib/features/inventory/inventory_page_split_01.dart:317-341`.
- **Witness:** revision `a289b5dc54821216f35cbcf39cef8f34ea2b596c`; `test/runtime_audit_w12_expiry_export_test.dart`; selector `AUD-T01C-W12-026 expiry export checks access and writes restart-safe CSV rows`; lines `25-246`, concurrent gate and postimages `208-246`; SHA-256 `2b40cce7b80e34f3cd25a6a1f4bee469146ec6687b1ab0e54f0a9a11aada4990`.
- The test drives the actual page button twice and holds both real file-picker seam calls until both overlap. It verifies both complete files match the independently derived fixture output and checks full durable batch and balance rows plus `sync_events`, `pending_sync_changes`, and `sync_queue` counts are unchanged. The overlap boundary and relevant output/state postimages match the central concurrency obligation. No production changes.
- Scope: two simultaneous local export actions for the expiry batch CSV; no other export formats or remote transport claim.

## PRD-025.sync — `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`

- **Indexed route:** supplier-price CSV selection in `lib/features/products/products_page_components_03.dart:369-453`, Product editor save, and owner persistence/sync in `lib/data/app_store_supplier_insights.dart:212-334`.
- **Witness:** revision `5f7aff4ad65c6464931db26500fabe92d5113fe0`; `test/runtime_audit_t01c_m02_w2_supplier_price_csv_sync_test.dart`; selector `AUD-T01C-M02-W2-PRD-025-SY-01 supplier CSV import writes its exact sync payload`; lines `62-223`; SHA-256 `bb5ffbfab1828c5a26978bf8a42c73ff4888bd08d81f85b2addb0a044dceb8e1`.
- The test invokes the actual editor CSV button through the supported file-picker seam, saves the imported row via the UI, independently reads the normalized durable supplier-price row, decodes the exact create event payload, and checks unsynced state plus one matching pending-sync and one sync-queue row. The exact entity identity and all imported business fields are asserted. It makes no remote receive/ACK claim.
- Scope: local CSV-imported supplier-price create serialization and outbox staging only.

These are manager-reviewed proposals for central review, not central acceptance. Both remain `NOT_RUN`.
