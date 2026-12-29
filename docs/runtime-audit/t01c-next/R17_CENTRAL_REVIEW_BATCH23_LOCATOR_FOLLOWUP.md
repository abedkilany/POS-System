# R17 central review — Batch 23 locator follow-up (2026-12-30)

Parent: `07f8c94c99e3fe9d9c4fe082a6d4c93bbdd1d7e5`. This is a structural correction and routing addendum, not a new semantic acceptance batch. All execution remains NOT_RUN. Official ledger remains **3173 ACCEPTED_NOT_RUN / 3426 applicable (92.6153%) / 253 open (151 PARTIAL, 102 MISSING) / 2 owner-approved N/A**. Batch 23 review is preserved as the historical observation at its pinned revision.

## Seven selector discrepancies

The reported AUD identifiers were not literal test titles. The following existing merged declarations are now located for independent semantic review. These are candidate anchors, not evidence acceptance.

| Requirement | Actual candidate locator | Literal title / scope |
|---|---|---|
| INV-019.retry_idempotency | [test/runtime_audit_r17_a02_single_transfer_retry_scope_test.dart:9](https://github.com/abedkilany/POS-System/blob/07f8c94c99e3fe9d9c4fe082a6d4c93bbdd1d7e5/test/runtime_audit_r17_a02_single_transfer_retry_scope_test.dart#L9) | single-item transfer UI shares the INV-018 replay writer and witness |
| INV-025.retry_idempotency | [test/runtime_audit_r17_a02_warehouse_inventory_print_retry_test.dart:103](https://github.com/abedkilany/POS-System/blob/07f8c94c99e3fe9d9c4fe082a6d4c93bbdd1d7e5/test/runtime_audit_r17_a02_warehouse_inventory_print_retry_test.dart#L103) | PDF build failure happens before platform dispatch and layout signal; additional selectors at lines 131, 152, 173 |
| MFG-002.retry_idempotency | [test/runtime_audit_r17_a02_bom_update_retry_test.dart:30](https://github.com/abedkilany/POS-System/blob/07f8c94c99e3fe9d9c4fe082a6d4c93bbdd1d7e5/test/runtime_audit_r17_a02_bom_update_retry_test.dart#L30) | same BOM update request replays once and a distinct edit records once |
| MFG-006.retry_idempotency | [test/runtime_audit_r17_a02_open_order_retry_test.dart:47](https://github.com/abedkilany/POS-System/blob/07f8c94c99e3fe9d9c4fe082a6d4c93bbdd1d7e5/test/runtime_audit_r17_a02_open_order_retry_test.dart#L47) | same open-order edit request replays once; a distinct edit adds one event |
| PUR-004.retry_idempotency | [test/runtime_audit_r17_a02_purchase_create_retry_test.dart:205](https://github.com/abedkilany/POS-System/blob/07f8c94c99e3fe9d9c4fe082a6d4c93bbdd1d7e5/test/runtime_audit_r17_a02_purchase_create_retry_test.dart#L205) | received purchase retry survives restart without duplicate receipt or accounting effects; additional initial settlements witness at line 406 |
| PUR-005.concurrency | [test/runtime_audit_r17_a02_purchase_receive_concurrency_test.dart:145](https://github.com/abedkilany/POS-System/blob/07f8c94c99e3fe9d9c4fe082a6d4c93bbdd1d7e5/test/runtime_audit_r17_a02_purchase_receive_concurrency_test.dart#L145) | overlapping receipt commits one complete receipt per purchase |
| PUR-012.retry_idempotency | [test/runtime_audit_purchase_return_refund_race_test.dart:643](https://github.com/abedkilany/POS-System/blob/07f8c94c99e3fe9d9c4fe082a6d4c93bbdd1d7e5/test/runtime_audit_purchase_return_refund_race_test.dart#L643) | purchase-return refund replay returns its original amount after entitlement is used; related same-key concurrent and receipt-cache witnesses at lines 710 and 840 |

## Three reference/import discrepancies

- **SYS-014.permissions**: repaired the test-only import from nonexistent `lib/core/services/lan_sync_settings.dart` to `lib/core/services/lan_sync_service.dart`, which conditionally exports the IO implementation containing `LanSyncSettings`, `load()` and `toJson()`. Witness `test/runtime_audit_r17_a04_w2_sys014_pairing_permission_test.dart` (SHA-256 after correction: `6457d5d7945959844514d4f0f95217dd88e4f46e869307d80ad738c2ae507251`). No application source modified and no compile/test execution. Retain PARTIAL pending independent widget/permission semantics review.
- **AUX-023.failure_atomicity**: structural false alarm corrected. The import of `./server_api/admin/password-reset.js` belongs to the embedded Node `--input-type=module -e` script, not the test file's own module imports. The target exists at [repository root](https://github.com/abedkilany/POS-System/blob/07f8c94c99e3fe9d9c4fe082a6d4c93bbdd1d7e5/server_api/admin/password-reset.js); it uses a single data-modifying SQL CTE for grant issuance and prior-grant retirement. The authored test requires disposable PostgreSQL, runs a child process from repository root, injects a prior-grant retirement failure, expects HTTP 500 and verifies the old grant is the only surviving grant. Retain PARTIAL; exact environment/schema and UI/service boundary remain subject to review.
- **SAL-004.restart**: the legacy witness path remains absent from the integrated tree. Do not accept or point at an unrelated test; recover and independently validate an exact merged witness.

## Next routing

Move the seven locator discrepancies, SYS-014 and AUX-023 into semantic review; retain SAL-004 in missing-reference repair. Official gap statuses and all counts are unchanged. No tests, analyzer, build, app or Actions invoked; no merge to main.
