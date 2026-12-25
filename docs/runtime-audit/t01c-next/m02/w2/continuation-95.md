# M02-W2 continuation 95

**Prior head:** `a15a31fb7dc0e393fe43cd99dc9c59e8d2629313`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review and structural checks only. No test, analyzer, build, application, or runtime execution. `SET-014.physical_reads_writes` remains PARTIAL / NOT_RUN.

## SET-014.physical_reads_writes durable postimages

The same new UI witness (`test/runtime_audit_w15_device_policy_test.dart:243-311`) directly queries the typed `settings` table for `store_profile_v5` after each SettingsPage switch action and checks `allowNegativeStock` equals false and then true. The SettingsPage calls `updateStoreProfile` with the switch value (`lib/features/settings/settings_page_sections.dart:180-192`), whose persistence path stores the profile scalar (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357; lib/core/storage/sqlite/business_sqlite_store_purchase_reports.dart:822-836`).

This is physical state evidence for both writes on the indexed UI path. It remains PARTIAL / NOT_RUN pending independent review.
