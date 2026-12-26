# SET-005.failure_atomicity — Priority A existing witness proposal

## Disposition proposal

- **Requirement/owner/lane:** `SET-005.failure_atomicity` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Proposed manager disposition:** `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`, limited to organization-branding profile persistence failure.
- **Execution:** `NOT_RUN`; this lane did not run the existing test, analyzer, build, app, or Actions.

## Route and existing witness

The organization-branding dialog in `lib/features/settings/settings_page_organization_actions.dart:286-464` updates `logoDataBase64`, filename, MIME type, and footer in a `StoreProfile`, then awaits `_saveOrganizationProfile`. The persistence owner is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-360`.

The existing `AUD-T01C-W14-SET-005-FA-01` case in `test/runtime_audit_w14_store_currency_test.dart:1083-1145` installs a failure trigger on the `store_profile_v5` settings row, then asks `updateStoreProfile` to change `logoFileName` and other profile fields. After the rejected write, it checks the prior in-memory profile (including logo filename), unchanged serialized settings value, no `store_profile` sync change, and the profile after reload.

- **Test revision:** `d367646a3ec5fd93a0d1dfc8eb2ccda64f269d92`
- **File SHA-256:** `d03dc8727b311f17978f768b8fa0b62257859de73942b7b71a7d5b59966ffd8c`
- **Failure seam:** temporary `BEFORE INSERT ON settings` trigger scoped to `store_profile_v5`.
- **Independent postimage:** UI-owned profile values remain at their captured preimage in memory and on disk after the save failure; no profile sync projection is added.

## Scope and limits

This is an eligible static proposal for failure at the organization-branding profile write, reusing the existing direct witness rather than duplicating it. It does not exercise the platform file picker, malformed image bytes, or logo-file upload itself, and it cannot establish the file picker’s user-facing invalid-value behavior. Central status remains unchanged pending review and execution.
