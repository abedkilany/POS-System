# R18 Batch 27 — central resumption and intake review (2026-12-30)

Central baseline: `cfd7d024ca7cda609101319cdbfd89bb0b3781ac` (final owner-approved assignment contracts), acceptance baseline `63e13c3bf0e8d8ee23c7d66301000e6bd0317597`.

## Authoritative scope

3,428 indexed pairs; 3,426 applicable; 3,220 accepted statically (93.9872% applicable); 206 open (111 PARTIAL, 95 MISSING); two owner-approved N/A. All execution NOT_RUN. T01c remains OPEN. No acceptance, integration, or runtime result is claimed by this intake.

The final assignment CSV has 206 unique keys and matches all 206 routing keys and their baseline statuses exactly; 63 rows have owner-approved functional policy contracts. Approval is not evidence acceptance. All six published delivery heads descend directly from the finalized assignment baseline (none behind it).

| Architect | Assigned | Delivery ref / pinned head | Commits ahead | Changed files | Assigned witness path changed | Assigned production path changed | Neither assigned path changed |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| A01 | 38 | `audit/t01c/r18/a01-batch27` @ `26693e11cca70a87f714c56df145393e8f553be0` | 5 | 14 | 26 | 9 | 12 |
| A02 | 37 | `a02/runtime-audit-batch27` @ `91cb77b77194490675cadae54eebbced04328fa1` | 1 | 25 | 37 | 37 | 0 |
| A03 | 25 | `audit/t01c/r18/a03-batch27` @ `da82d7a4bd988fc02ed914b3f021f266534ae16e` | 1 | 18 | 25 | 25 | 0 |
| A04 | 32 | `A04/batch27` @ `9f3094ea26b48a7525d89d9aa78a7bee20e68f0d` | 8 | 56 | 31 | 32 | 0 |
| A05 | 38 | `audit/t01c/next/a05-batch27` @ `b7cda66b2e74a8c067f13a2ac1b67bf9548cb8ff` | 1 | 22 | 38 | 36 | 0 |
| A06 | 36 | `a06/r18-batch27` @ `9a3095e275d8b84721f11e5d79cd323a08d1f391` | 2 | 16 | 28 | 25 | 7 |

Path coverage is an intake signal only, not a semantic verdict or evidence count. Existing alternative witnesses and helper changes may be legitimate but require exact mapping and review. No live architect/worker process state is asserted.

## Confirmed integration conflict and concrete witness hold

- A03 and A04 both change `lib/core/services/account_auth_service.dart`; A03 is the named production owner in the assignment rows. A04 adds a crypto import and stable refresh request ID plus POST body; A03 adds dart:math, request-ID helpers, device access, protected migration and other auth request changes. The import area also overlaps. Do not choose one entire file over the other: reconcile both sets of behavior in a dedicated integration review, preserving both contracts, and inspect affected callers and tests before accepting either dependent path.
- **AUX-078.retry_idempotency remains open.** A04 witness `test/runtime_audit_r17_a05_w3_aux078_retry_idempotency_test.dart` at `9f3094ea26b48a7525d89d9aa78a7bee20e68f0d` mounts the Settings route and verifies a repeated request ID, but its MockClient always returns HTTP 200 with no rotated tokens, does not simulate lost response, does not exercise server receipt/rotation, and does not reopen the durable cache. It proves a narrower client request-shape/cache case only, not the assigned acceptance criteria: lost-response replay with one server rotation, coherent encrypted tokens/cache after reopen, and separate intent. Require controlled server-side receipt/rotation and missed-response/reopen witness before promotion.
- 19 assigned keys have neither their listed production nor listed witness path changed; prioritize exact evidence mapping rather than assuming implementation completion:
  - A01: `ACC-012.reversal`, `ACC-013.reversal`, `ACC-014.reversal`, `ACC-017.reversal`, `ACC-018.reversal`, `ACC-016.retry_idempotency`, `CSH-002.reversal`, `AUX-015.sync`, `INV-002.sync`, `INV-003.invalid_boundary`, `INV-008.retry_idempotency`, `INV-009.retry_idempotency`
  - A06: `AUX-035.normal`, `AUX-035.invalid_boundary`, `AUX-035.permissions`, `AUX-035.physical_reads_writes`, `AUX-035.restart`, `SAL-019.calculation`, `SAL-019.retry_idempotency`
- 36 changed-file occurrences are not in that architect's literal production/witness path union. These may be necessary supporting changes; review scope and handoff before integration rather than automatically rejecting them.

## Unlisted path review queue
### A01
- `lib/features/settings/organization_logo_input_validation.dart`
- `test/runtime_audit_r17_a01_w2_acc012_sync_test.dart`
- `test/runtime_audit_r17_a01_w2_acc013_sync_test.dart`
- `test/runtime_audit_r17_a01_w3_acc017_sync_test.dart`
- `test/runtime_audit_r17_a01_w3_acc018_sync_test.dart`
- `test/runtime_audit_r17_a01_w3_acc019_sync_test.dart`

### A02
- `lib/features/sales/sales_page_quick_products.dart`
- `test/runtime_audit_t01c_next_subscriber_admin_api_test.mjs`

### A04
- `lib/core/services/account_auth_service.dart`
- `lib/core/services/direct_peer_pairing_service.dart`
- `lib/core/services/lan_sync_service_io.dart`
- `lib/core/services/lan_sync_service_io_methods_01.dart`
- `lib/core/services/lan_sync_service_io_methods_02.dart`
- `lib/core/services/local_database_service_impl_03.dart`
- `lib/core/storage/sqlite/business_sqlite_store_payload_batches.dart`
- `lib/core/sync_unified/lan_sync_transport_adapter.dart`
- `lib/core/sync_unified/sync_device_state.dart`
- `lib/core/sync_unified/sync_transport_adapter.dart`
- `lib/core/sync_unified/unified_sync_engine.dart`
- `lib/features/settings/sync_setup_page.dart`
- `server_api/_db.js`
- `server_api/auth/session.js`
- `test/runtime_audit_r17_a04_w1_aux011_permissions_test.dart`
- `test/runtime_audit_r17_a04_w1_aux025_direct_controller_sync_test.dart`
- `test/runtime_audit_r17_a04_w3_aux069_snapshot_failure_atomicity_test.dart`
- `test/runtime_audit_r17_a04_w3_sys044_lan_revocation_replay_test.dart`
- `test/runtime_audit_r17_a04_w3_sys044_lan_revocation_reset_failure_test.dart`
- `test/runtime_audit_r17_a05_w3_aux078_concurrency_test.dart`
- `test/runtime_audit_r17_a05_w3_aux078_failure_atomicity_test.dart`
- `test/runtime_audit_r17_a05_w3_aux078_retry_idempotency_test.dart`
- `test/runtime_audit_sync_lifecycle_test.dart`
- `test/runtime_audit_sync_settings_test.dart`
- `test/unified_sync_engine_test.dart`

### A05
- `docs/FILE_INDEX.md`
- `lib/core/services/app_logging_service_split_02.dart`
- `lib/features/settings/settings_page_backup_helpers.dart`

## Next execution sequence

1. Preserve all six pinned heads. Reconcile A03/A04 auth overlap and verify helper/API compatibility for each delivery before any integration.
2. Map each of the 206 exact keys to the final owner-approved contract and the changed or existing witness selector; inspect observable assertions and production route. Prioritize the 19 unmapped-by-diff keys and AUX-078.retry_idempotency hold.
3. Apply only verified scoped integration/repair changes. Central ledger promotions require exact pinned witness, source/selector/hash, and independent static review of the required axis. No status change merely for branch publication, file changes, or policy approval.
4. Never run tests, Analyzer, Build, app, Actions, or merge main during this static phase. Do not start T02 before T01c gate is met and owner authorizes execution.
