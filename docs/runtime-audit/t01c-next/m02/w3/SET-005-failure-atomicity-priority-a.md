# SET-005.failure_atomicity — Priority A existing witness proposal

## Disposition proposal

- **Requirement/owner/lane:** `SET-005.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Current evidence:** relevant direct-store failure witness; not yet eligible as an accepted-not-run proposal for the indexed SettingsPage consumer.
- **Proposed manager disposition:** `PARTIAL / UNRESOLVED` pending the narrow UI-route extension below.
- **Execution:** `NOT_RUN`; this lane did not run the existing test, analyzer, build, app, or Actions.

## Route and existing witness

The organization-branding dialog in `lib/features/settings/settings_page_organization_actions.dart:286-464` updates `logoDataBase64`, filename, MIME type, and footer in a `StoreProfile`, then awaits `_saveOrganizationProfile`. The persistence owner is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-360`.

The existing `AUD-T01C-W14-SET-005-FA-01` case in `test/runtime_audit_w14_store_currency_test.dart:1083-1145` installs a failure trigger on the `store_profile_v5` settings row, then calls `updateStoreProfile` directly to change `logoFileName` and other profile fields. After the rejected write, it checks the prior in-memory profile (including logo filename), unchanged serialized settings value, no `store_profile` sync change, and the profile after reload. This establishes the service write boundary but bypasses the indexed SettingsPage dialog callback.

- **Test revision:** `d367646a3ec5fd93a0d1dfc8eb2ccda64f269d92`
- **File SHA-256:** `d03dc8727b311f17978f768b8fa0b62257859de73942b7b71a7d5b59966ffd8c`
- **Failure seam:** temporary `BEFORE INSERT ON settings` trigger scoped to `store_profile_v5`.
- **Independent postimage:** UI-owned profile values remain at their captured preimage in memory and on disk after the save failure; no profile sync projection is added.

## Scope and limits

The concrete remaining dependency is an isolated UI failure witness that opens the SettingsPage organization-branding dialog, edits a field, submits through the dialog callback while the exact settings trigger is armed, and verifies route outcome plus the in-memory and durable preimage. The existing W14 case remains relevant service-level evidence but does not close this indexed consumer. The platform file picker and malformed image boundary are separate scope. Central status remains unchanged.
