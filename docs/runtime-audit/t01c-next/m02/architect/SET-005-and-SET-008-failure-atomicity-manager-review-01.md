# SET-005 and SET-008 failure atomicity — manager review 01 (open)

- **Central rows:** both remain `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger unchanged.

## Shared owner-source failure boundary

For both organization branding and document numbering, the SettingsPage consumer constructs a new `StoreProfile` and calls `updateStoreProfile`. At production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, `updateStoreProfile` assigns `_storeProfile` and records an in-memory profile sync change before it awaits persistence (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). Thus the new UI tests' expected unchanged in-memory profile/sync preimages conflict with source order after the injected write failure. These candidates are useful defect investigations; they are not eligible acceptance proposals without an authorized consistency/recovery contract or source correction.

## SET-005.failure_atomicity — branding save

W3 candidate revision `b1d2589468b9e3538babfb0cff6a58e62efce7ac`, `test/runtime_audit_t01c_m02_w3_branding_failure_ui_test.dart`, selector `AUD-T01C-M02-W3-SET-005-FA-02 failed branding dialog save preserves profile preimage`, lines `37-143`, SHA-256 `f20877ea7855544ccba71008efa3f975a0336f6cf77089ae7ae16f0713f04f43`, drives the actual branding dialog under the trigger and checks callback error plus profile, pending/event/queue, and in-memory sync postimages. Acceptance is also held because the central `required_evidence` locator points to `settings_page_financial_actions.dart:22-574`, while the branding consumer is `settings_page_organization_actions.dart:286-464`.

## SET-008.failure_atomicity — document numbering save

W3 candidate `891ac4bdbd94d4af8e4c49aa6640cc0886707fbe`, `test/runtime_audit_t01c_m02_w3_document_numbering_failure_ui_test.dart`, selector `AUD-T01C-M02-W3-SET-008-FA-02 failed document numbering dialog save preserves profile preimage`, lines `37-145`, SHA-256 `64318a60606136d65ece8ba7ffe20afa63ae0eb3aff41845f32e0d19f0146486`, drives the actual dialog and checks durable preimage, queue, and sync postimages, but the expected unchanged in-memory profile/sync conflicts with the owner source. Keep as defect evidence, not acceptance. `SET-008.cross_module` remains separate; no non-settings invoice-prefix consumer was found and owner contract confirmation is pending.
