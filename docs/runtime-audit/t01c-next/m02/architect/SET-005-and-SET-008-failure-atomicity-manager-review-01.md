# SET-005 and SET-008 failure atomicity — manager review 01 (held open)

- **Central rows:** both remain `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** existing W14 profile failure evidence is relevant but neither row is eligible for acceptance yet; it bypasses the indexed SettingsPage consumer.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Evidence is reused, not duplicated, and central rows are unchanged.

## Shared witness and exact gap

The existing isolated test `test/runtime_audit_w14_store_currency_test.dart`, selector `AUD-T01C-W14-SET-008-FA-01` (also includes SET-005 in its combined selector), lines `1083-1145`, SHA-256 `d03dc8727b311f17978f768b8fa0b62257859de73942b7b71a7d5b59966ffd8c`, injects failure on `store_profile_v5` and checks profile preimage in memory and durable SQLite, absence of the in-memory profile sync change, and reload. It calls `updateStoreProfile` directly.

Both central rows point to `lib/features/settings/settings_page_financial_actions.dart:22-574` plus the profile persistence owner. SET-005 concerns the branding action; SET-008 concerns document numbering. Neither indexed dialog/action is driven by the existing witness. This matches the central reason that exact indexed boundary/consumer, failure point, or affected field still needs coverage.

W3 has now recorded the specific UI extensions in commits `acfb75e6` (SET-005) and `0f81c942` (SET-008): drive the relevant SettingsPage dialog/action under the injected profile-write failure and assert the route outcome and profile preimage. Keep both requirements `PARTIAL / UNRESOLVED` until that consumer path is independently witnessed or the central architect clarifies the indexed boundary.
