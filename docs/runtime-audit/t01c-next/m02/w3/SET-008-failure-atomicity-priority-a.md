# SET-008.failure_atomicity — Priority A existing witness proposal

## Disposition proposal

- **Requirement/owner/lane:** `SET-008.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Current evidence:** relevant direct-store failure witness; not yet eligible as an accepted-not-run proposal for the indexed SettingsPage consumer.
- **Proposed manager disposition:** `PARTIAL / UNRESOLVED` pending a narrow UI-route witness.
- **Execution:** `NOT_RUN`; this lane did not run the existing test, analyzer, build, app, or Actions.

## Route and existing witness

At production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, the financial-settings document-numbering dialog in `lib/features/settings/settings_page_financial_actions.dart:575-666` returns a new `DocumentNumberingSettings` and saves it via `_saveOrganizationProfile`. The profile persistence path is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-360`.

An existing direct-store witness covers the exact profile-write failure. In `test/runtime_audit_w14_store_currency_test.dart`, selector `AUD-T01C-W14-SET-008-FA-01` (lines 1083-1145), a temporary trigger aborts the `store_profile_v5` settings insert. The proposed invoice prefix is `ROLLBACK-`. After the rejected update it checks the prior in-memory profile including `documentNumbering.invoicePrefix`, the unchanged serialized `settings` value, no `store_profile` in-memory sync change, and the profile after reload. However, the case calls `updateStoreProfile` directly and bypasses `_editDocumentNumbering` in the indexed settings UI.

- **Test revision:** `d367646a3ec5fd93a0d1dfc8eb2ccda64f269d92`
- **File SHA-256:** `d03dc8727b311f17978f768b8fa0b62257859de73942b7b71a7d5b59966ffd8c`
- **Fixture:** existing isolated Phase 5 SQLite store and direct `settings` table observer.
- **Failure seam:** temporary `BEFORE INSERT ON settings` trigger scoped to `store_profile_v5`.
- **Independent postimage:** in-memory and durable profile remain at the captured preimage after failure; sync projection has no profile update; reload preserves the old profile.

## Scope and limits

The concrete remaining dependency is an isolated UI failure witness that opens the document-numbering dialog, edits the invoice prefix, submits through its callback while the same settings trigger is armed, and checks callback outcome plus the in-memory and durable profile preimage. The existing W14 test remains relevant service-boundary evidence but does not close the indexed consumer. It also does not establish downstream invoice numbering behavior or cover concurrent profile writes. Central status remains unchanged.
