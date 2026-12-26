# M03-W3 proposal — `AUX-078.normal`

- **Pinned central current:** `PARTIAL / TEST_ONLY`, reason `DIRECT_ENTITLEMENT_SERVICE_REFRESH_WITHOUT_SETTINGS_ENTRY`; source snapshot `21992f8889976dc2c9a5988d39f2944eca8e1af2`; execution `NOT_RUN`.
- **Proposed:** retain `PARTIAL / TEST_ONLY` with an added Settings-entry candidate. `test/runtime_audit_t01c_m03_w3_settings_update_and_entitlement_entry_test.dart:101-170`, selector `M03 Settings sync entry refreshes and persists Direct entitlement`, uses the actual Sync settings entry with a saved account token and a controlled positive refresh response, then checks one refresh request and the updated entitlement.
- **Indexed route:** `lib/features/settings/settings_page_sync.dart:105-107` invokes `_refreshDirectSyncPlanAccess` when the sync card starts; `lib/features/settings/settings_page_sync_configuration.dart:15-115` performs account refresh and positive-result handling.
- **Limit:** this candidate covers the cached account-session refresh branch; the fallback store entitlement check and failure policy remain outside this witness. Authored only; keep open pending independent review/execution.
