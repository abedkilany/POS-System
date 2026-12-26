# M03-W3 proposal — `AUX-078.failure_atomicity`

- **Pinned central current:** `PARTIAL / UNRESOLVED`, reason `DIRECT_ENTITLEMENT_503_PRESERVES_LOCAL_CACHE_PREIMAGE`; source snapshot `21992f8889976dc2c9a5988d39f2944eca8e1af2`; execution `NOT_RUN`.
- **Proposed:** `PARTIAL / TEST_ONLY`. Existing candidate `test/runtime_audit_t01c_m03_w3_direct_entitlement_cache_test.dart:220-278`, selector `M03 failed Direct entitlement refresh preserves cached session state`, file SHA-256 `566552453217e185fba4a45eb94393638cd4de4c7bb7b9bcfae86992ef9fcffd`, injects a 503, skips cache replacement on the failed result, and independently compares exact SQLite cache JSON before/after plus loaded account token and entitlement. Round 27 adds the successful Settings Sync entry branch at lines 101-170.
- **Indexed route:** `lib/features/settings/settings_page_sync.dart:105-107`; `lib/features/settings/settings_page_sync_configuration.dart:15-115`.
- **Limit:** failed refresh is exercised at service level, not through the mounted Settings card; remote partial effects and the fallback store-entitlement route remain unknown. Retain PARTIAL pending those assertions. No acceptance is claimed.
