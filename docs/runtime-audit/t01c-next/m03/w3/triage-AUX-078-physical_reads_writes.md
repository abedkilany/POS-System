# M03-W3 proposal — `AUX-078.physical_reads_writes`

- **Pinned central current:** `PARTIAL / TEST_ONLY`, reason `DIRECT_ENTITLEMENT_CACHE_INDEPENDENT_SQLITE_AND_SECURE_READBACK`; source snapshot `21992f8889976dc2c9a5988d39f2944eca8e1af2`; execution `NOT_RUN`.
- **Proposed:** retain `PARTIAL / TEST_ONLY` with the same Settings-entry candidate as `AUX-078.normal`. Its lines 156-168 independently query the SQLite `AccountAuthCache` row, verify entitlement value and token omission from JSON, and read updated account/refresh tokens through secure cache.
- **Indexed route:** `lib/features/settings/settings_page_sync.dart:105-107`; `lib/features/settings/settings_page_sync_configuration.dart:15-115`.
- **Limit:** the candidate follows a successful account-session response only; it does not establish fallback entitlement writes or failed-refresh behavior through this page entry. Authored only, not executed; keep open pending independent review/execution.
