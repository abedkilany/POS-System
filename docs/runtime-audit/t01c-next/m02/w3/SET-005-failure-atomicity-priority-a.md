# SET-005.failure_atomicity — Priority A existing witness proposal

## Disposition proposal

- **Requirement/owner/lane:** `SET-005.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Current evidence:** direct-store witness plus a new unrun SettingsPage branding-dialog failure candidate.
- **Proposed manager disposition:** `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS` for failure during the branding profile save callback, pending manager review.
- **Execution:** `NOT_RUN`; this lane did not run the existing test, analyzer, build, app, or Actions.

## Route and existing witness

The organization-branding dialog in `lib/features/settings/settings_page_organization_actions.dart:286-464` updates `logoDataBase64`, filename, MIME type, and footer in a `StoreProfile`, then awaits `_saveOrganizationProfile`. The persistence owner is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-360`.

The existing `AUD-T01C-W14-SET-005-FA-01` case in `test/runtime_audit_w14_store_currency_test.dart:1083-1145` establishes the service write boundary but bypasses the indexed SettingsPage dialog callback. A new isolated UI witness now opens the actual SettingsPage organization-branding dialog, edits its footer field, and saves while a temporary trigger aborts the `store_profile_v5` settings insert.

- **Test revision:** `d367646a3ec5fd93a0d1dfc8eb2ccda64f269d92`
- **File SHA-256:** `d03dc8727b311f17978f768b8fa0b62257859de73942b7b71a7d5b59966ffd8c`
- **Failure seam:** temporary `BEFORE INSERT ON settings` trigger scoped to `store_profile_v5`.
- **Independent postimage:** the callback error is observed; the in-memory footer/logo, serialized durable profile, `pending_sync_changes`, `sync_events`, and in-memory profile sync changes remain at the captured preimage.

New indexed consumer witness:

- **Test revision:** `548ecfd59f7cc02ca6bb2db06fba7cc7a58dca26`
- **File:** `test/runtime_audit_t01c_m02_w3_branding_failure_ui_test.dart`
- **Selector:** `AUD-T01C-M02-W3-SET-005-FA-02 failed branding dialog save preserves profile preimage`
- **Relevant lines:** `37-132`
- **Full-file SHA-256:** `2e935dc6312ba1b5095d01ba8f6e56da8ecfd0933b1ffed238d35cf5f7807382`

## Scope and limits

This is an eligible static proposal for the indexed branding save callback. It covers a footer edit and profile persistence failure, not the platform file picker or malformed image-byte boundary. The candidate is unrun and no central status change is claimed; review remains pending.
