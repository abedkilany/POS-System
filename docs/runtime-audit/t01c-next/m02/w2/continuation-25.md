# M02-W2 continuation 25

**Prior head:** `b88a93122bc4368379e1d088fc084d9652740bbb`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## SET-011.normal candidate for independent review

The current normal witness is `test/runtime_audit_w15_device_policy_test.dart:293-329`, case `AUD-T01C-W15-012`. It mounts `SettingsPage`, taps the Dark theme option, and asserts both the parent-rendered `ThemeMode.dark` value and `store.runtime.loadThemeMode() == ThemeMode.dark` at lines 317-321. The page control dispatches the selected mode through `onThemeModeChanged` at `lib/features/settings/settings_page_sections.dart:223-240`; the owner save/load uses the `theme_mode_v1` scalar through `LocalDatabaseService` at `lib/data/app_store_access_auth.dart:168-179`.

This is a specific observable success path for the indexed theme-change action and is recorded as a candidate locator in the W2 lane manifest. It remains `PARTIAL` / `NOT_RUN` until independent review. The central `required_evidence` link currently points at `settings_page_financial_actions.dart` despite the indexed description being “Change theme; Settings”; the live theme control is in `settings_page_sections.dart` as cited above. No acceptance is claimed and the test was not run.
