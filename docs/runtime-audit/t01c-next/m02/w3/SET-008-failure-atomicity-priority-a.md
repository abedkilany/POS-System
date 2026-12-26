# SET-008.failure_atomicity — Priority A UI witness proposal

## Disposition proposal

- **Requirement/owner/lane:** `SET-008.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Current evidence:** existing direct-store witness plus a new unrun SettingsPage document-numbering dialog candidate.
- **Proposed manager disposition:** `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS` for the document-numbering dialog save failure, pending manager review.
- **Execution:** `NOT_RUN`; this lane did not run the test, analyzer, build, app, or Actions.

## Route and witness

At production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, the financial-settings document-numbering dialog in `lib/features/settings/settings_page_financial_actions.dart:575-666` returns a new `DocumentNumberingSettings` and saves it via `_saveOrganizationProfile`. The profile persistence path is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-360`.

An existing direct-store witness (`AUD-T01C-W14-SET-008-FA-01`, `test/runtime_audit_w14_store_currency_test.dart:1083-1145`) verifies the service failure boundary but bypasses `_editDocumentNumbering`. The new UI witness opens the actual document-numbering dialog, edits the invoice prefix, and submits while a temp trigger aborts the `store_profile_v5` settings insert.

- **Test revision:** `891ac4bdbd94d4af8e4c49aa6640cc0886707fbe`
- **File:** `test/runtime_audit_t01c_m02_w3_document_numbering_failure_ui_test.dart`
- **Selector:** `AUD-T01C-M02-W3-SET-008-FA-02 failed document numbering dialog save preserves profile preimage`
- **Relevant lines:** `37-145`
- **Full-file SHA-256:** `64318a60606136d65ece8ba7ffe20afa63ae0eb3aff41845f32e0d19f0146486`
- **Failure seam:** temporary `BEFORE INSERT ON settings` trigger scoped to `store_profile_v5`.
- **Independent postimage:** callback error is observed; the in-memory profile, serialized setting, matching `pending_sync_changes`, `sync_events`, `sync_queue`, and in-memory sync projection retain their preimage. Durable queue rows are counted by joining `sync_queue.change_id` to `sync_events.id`.

## Scope and limits

This is an eligible static proposal for the document-numbering dialog save callback. It does not establish a downstream invoice-numbering consumer, which remains the separate `SET-008.cross_module` blocker, or cover concurrent profile writes. The candidate is unrun; central status remains unchanged pending review.
