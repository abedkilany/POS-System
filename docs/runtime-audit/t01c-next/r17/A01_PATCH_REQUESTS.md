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

## R17-A01-W2-02 — ACC-012.sync (Settle cheque)

The R17 shared-file ownership manifest does not assign these paths to another
architect. W2 proposes these narrowly scoped edits so the existing Phase 8
accounting transport carries the exact cheque row changed by `settleCheque`:

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `lib/core/services/local_database_service.dart` | Add the `cheques` collection to both Phase 8 snapshot table maps. | A01 implementation; no exclusive cross-architect owner listed. |
| `lib/core/snapshot/unified_snapshot.dart` | Include `cheques` in the existing cash/accounting snapshot section. | A01 implementation; no exclusive cross-architect owner listed. |
| `lib/core/services/local_database_service_impl_02.dart` | Add `cheques` to full-snapshot delete/insert order and receiver insert order; retain generic updated-at delta capture and upsert behavior. | A01 implementation; no exclusive cross-architect owner listed. |
| `test/runtime_audit_r17_a01_w2_acc012_sync_test.dart` | Add a source-to-same-company-receiver settlement-status delta witness and a foreign-company rejection assertion. | W2 witness; no test execution. |

No transport, company identity, permission, or dataset behavior outside cheque
row delivery is in scope. The receiving route's existing store-id check remains
the company-isolation guard. Test evidence will remain `NOT_RUN`.
