# SET-005.failure_atomicity — Priority A existing witness proposal

## Disposition proposal

- **Requirement/owner/lane:** `SET-005.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Current evidence:** direct-store witness plus a new unrun SettingsPage branding-dialog failure candidate.
- **Current proposed disposition:** `PARTIAL / UNRESOLVED`; acceptance is held because the current central `required_evidence` locator points to `settings_page_financial_actions.dart:22-574`, while the actual branding route is in `settings_page_organization_actions.dart:286-464`.
- **Execution:** `NOT_RUN`; this lane did not run the existing test, analyzer, build, app, or Actions.

## Route and existing witness

The organization-branding dialog in `lib/features/settings/settings_page_organization_actions.dart:286-464` updates `logoDataBase64`, filename, MIME type, and footer in a `StoreProfile`, then awaits `_saveOrganizationProfile`. The persistence owner is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-360`.

The existing `AUD-T01C-W14-SET-005-FA-01` case in `test/runtime_audit_w14_store_currency_test.dart:1083-1145` establishes the service write boundary but bypasses the indexed SettingsPage dialog callback. A new isolated UI witness now opens the actual SettingsPage organization-branding dialog, edits its footer field, and saves while a temporary trigger aborts the `store_profile_v5` settings insert.

- **Test revision:** `d367646a3ec5fd93a0d1dfc8eb2ccda64f269d92`
- **File SHA-256:** `d03dc8727b311f17978f768b8fa0b62257859de73942b7b71a7d5b59966ffd8c`
- **Failure seam:** temporary `BEFORE INSERT ON settings` trigger scoped to `store_profile_v5`.
- **Independent postimage:** the callback error is observed; the in-memory footer/logo, serialized durable profile, `pending_sync_changes`, `sync_events`, and in-memory profile sync changes remain at the captured preimage.

New indexed consumer witness:

- **Test revision:** `b1d2589468b9e3538babfb0cff6a58e62efce7ac`
- **File:** `test/runtime_audit_t01c_m02_w3_branding_failure_ui_test.dart`
- **Selector:** `AUD-T01C-M02-W3-SET-005-FA-02 failed branding dialog save preserves profile preimage`
- **Relevant lines:** `37-143`
- **Full-file SHA-256:** `f20877ea7855544ccba71008efa3f975a0336f6cf77089ae7ae16f0713f04f43`
- **Durable sync checks:** matching profile rows in `pending_sync_changes`, `sync_events`, and `sync_queue` are compared to their before counts; queue rows are joined through `sync_queue.change_id = sync_events.id`.

## Scope and limits

The concrete remaining dependency is central owner/architect confirmation or correction of the required-evidence mapping so this branding route is the indexed consumer for SET-005. The candidate is a good unrun UI witness for that route and includes the durable sync queue postimage, but it is not eligible for acceptance until the mapping mismatch is resolved. It covers a footer edit and profile persistence failure, not the platform file picker or malformed image-byte boundary. No central status change is claimed.
