# M02-W2 continuation 101

**Prior head:** `2cbea338688b1f02b1508741fab1498e12fae43c`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** test authored and source-reviewed; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-015.invalid_boundary` remains PARTIAL / NOT_RUN.

## SET-015.invalid_boundary malformed persisted policy candidate

Added `AUD-T01C-M02-W2-SET-015-INVALID` in `test/runtime_audit_w15_device_policy_test.dart:244-300`. It seeds a cash drawer with balance 10, sets the profile flag true through the runtime owner, then directly changes the durable `store_profile_v5.allowNegativeCashBalance` value to the invalid string `true`. After `reloadAllAfterDatabaseChange`, it checks that typed profile and `AccountingService` both fall back to false, the malformed raw durable value is still present, and a 25-unit cash outflow is denied.

The parser explicitly accepts only boolean true (`lib/models/store_profile_split_02.dart:714`); profile reload uses the persisted profile value (`lib/data/app_store_identity_users_credentials_persistence.dart:278-285`; `lib/data/app_store_startup_migrations_deferred_loading.dart:495-499`), and the Settings switch's interactive values are bools (`lib/features/settings/settings_page_sections.dart:198-210`). This candidate covers malformed persisted data and downstream policy application; it does not claim malformed interactive input. It remains PARTIAL pending independent review and NOT_RUN.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully; candidate recorded without acceptance.
