# M02-W2 continuation 94

**Prior head:** `9901b2f33e0a6c1a61d62515c61f792cfedae8fe`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review and structural checks only. No test, analyzer, build, application, or runtime execution. `SET-014.invalid_boundary` remains PARTIAL / NOT_RUN.

## SET-014.invalid_boundary boolean endpoint witness

Added `AUD-T01C-M02-W2-SET-014-INVALID` at `test/runtime_audit_w15_device_policy_test.dart:243-311`. It uses the public SettingsPage negative-stock switch, seeds the enabled state, taps it to false, directly queries `settings.value` for `store_profile_v5`, then taps back to true and reads the exact durable profile row again. At both endpoints it also checks the AppStore projection.

The SettingsPage switch is boolean-only and sends its value to `updateStoreProfile` (`lib/features/settings/settings_page_sections.dart:180-192`); that owner mutates and persists the profile (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). The candidate checks both supported boundary values through the owning UI and their physical postimages. It remains PARTIAL / NOT_RUN pending independent review.
