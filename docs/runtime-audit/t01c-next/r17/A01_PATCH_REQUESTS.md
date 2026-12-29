# A01 cross-owner patch requests

## R17-A01-W1-01 — ACC-016 retry idempotency

Primary owner: A03 (`lib/data/app_store_persistence_sync_core_maintenance.dart`).

`_AccountingSettingsTabState._updateDefaultTaxProfile` in
`lib/features/accounting/accounting_page_settings.dart:70-83` sends the full
current profile list and selected default through
`AccountingDomainPort.updateTaxConfiguration`. Replaying an unchanged
selection currently rebuilds the profile snapshot, records another
`store_profile` sync change, calls `_saveDirty(storeProfile: true, sync: true)`,
and for the standard profile writes the same legacy VAT setting again.

Please add a semantic no-op guard inside
`_AppStorePersistenceSyncCoreMaintenance.updateTaxConfiguration`, after input
normalization and requested-default validation but before assigning
`_storeProfile`, `_recordSyncChange`, `_saveDirty`, or
`AccountingService.updateDefaultVatRatePercent`. Return only when normalized
profile fields and the selected default match the persisted profile and the
tax configuration is already at its current configured version. Keep the
initial migration from an unconfigured legacy profile active. This avoids
repeated sync/audit/persistence side effects while preserving legitimate
changes.

Witness proposal: `test/runtime_audit_r17_a01_w1_acc016_retry_test.dart`,
selector `replaying the selected default tax profile preserves state without a second sync event`.
It calls the same domain method used by the indexed UI route twice with the
same three profiles/default selection, then compares the profile JSON and
durable `store_profile` sync event count. Execution remains NOT_RUN by plan.
