# Manager review — grouped Settings-entry witnesses

- Tracking owner/lane: M03 / M03-W3.
- Authority: central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`; current `after_status` is authoritative.
- Manager recommendation: support `ACCEPTED_NOT_RUN / TEST_ONLY` for the four keys below and submit them for central architect review. No central ledger row is changed here.
- Execution: `NOT_RUN`; tests are authored but uncompiled and unexecuted.

## Shared witness and source

- Test revision: `8d5afb224fd4feabbe0443719a9781759c7746fd`.
- Test: `test/runtime_audit_t01c_m03_w3_settings_update_and_entitlement_entry_test.dart`.
- Full-file SHA-256: `c228ca432e7bfffc36ae1aa8a75167a2c07a25cc47cfd6f5fdb09b3c40f251e1` (independently recomputed).
- Fixture: `test/runtime_audit_t01c_m03_fixture.dart`, SHA-256 `108a753cc46ef70f6e0078fa43c1b0e84ab5a7c58650f0360348d0f4783c397a`.
- Settings update route at source revision `02b8cef554d2caf26b485b6813e366963d97ee49`: `lib/features/settings/settings_page_update_widgets.dart:85-143, 366-375`; manifest parsing/validation: `lib/core/services/app_update_service_io.dart:193-206`.
- Direct entitlement entry at source revision `02b8cef554d2caf26b485b6813e366963d97ee49`: `lib/features/settings/settings_page_sync.dart:105-107` starts `_refreshDirectSyncPlanAccess`; `lib/features/settings/settings_page_sync_configuration.dart:15-123` refreshes cached account sessions or falls back to store entitlement checks and updates the capability state.

## Per-key proposals

| Requirement | Current status/category | Proposed status/category | Exact evidence and expected outcome |
|---|---|---|---|
| `AUX-031.normal` | `PARTIAL / TEST_ONLY` | `ACCEPTED_NOT_RUN / TEST_ONLY` | Selector `M03 Settings update action fetches and rejects an incomplete manifest`, test lines 19-108. The actual About-page Check for updates action sends the manifest GET, receives a complete version/build/Windows installer response, stores version `99.0.0` with no error, and renders the Install Update action. The expected update value is independently derived from the controlled manifest. This closes the missing Settings action/result path; no download or install is claimed. |
| `AUX-031.invalid_boundary` | `PARTIAL / TEST_ONLY` | `ACCEPTED_NOT_RUN / TEST_ONLY` | Same selector, test lines 89-104. A second 200 response has version/build but no Windows installer fields. Source `fetchLatest()` returns null when the version or Windows installer is missing; the test asserts no latest update, no installer path, and that Check for updates remains rendered. |
| `AUX-078.normal` | `PARTIAL / TEST_ONLY` | `ACCEPTED_NOT_RUN / TEST_ONLY` | Selector `M03 Settings sync entry refreshes and persists Direct entitlement`, lines 110-179, plus `M03 Settings Sync entry checks local Host fallback entitlement`, lines 181-240. Opening Settings → Sync triggers the cached-account session refresh and, with no account cache, the local Host fallback request. Both controlled positive responses reach the Direct capability action; the session branch refreshes account and refresh tokens and sets Direct entitlement true. |
| `AUX-078.physical_reads_writes` | `PARTIAL / TEST_ONLY` | `ACCEPTED_NOT_RUN / TEST_ONLY` | Same two entitlement selectors. The cached-session branch independently reads `local_key_values` to confirm `directSyncEnabled=true` and that account tokens are absent from the row JSON, then reads refreshed account/refresh tokens from secure storage. The no-token fallback branch independently compares the SQLite key/value snapshot before and after and confirms no account cache is created. |

## Limits

The update-service candidate is Windows-gated; execution is not claimed. It checks manifest lookup and visible actions only, not downloading or installing an update. The entitlement cases cover successful account-session and successful local Host fallback responses; denied/unknown entitlement and failed-refresh paths are not included in these four proposals. Each axis is independently supported by an action/result or a direct durable/secure readback assertion; the shared test does not count the same assertion as multiple axes. No production source, central ledger, or shared fixture was changed.
