# M01-W2 ACC-019.sync triage proposal — 2026-12-26

**Proposal only. Proposed category: IMPLEMENTATION_DEFECT; proposed status: BLOCKED. Execution remains NOT_RUN. No acceptance is claimed.**

## Indexed owner route and source

- Source snapshot: `02b8cef554d2caf26b485b6813e366963d97ee49`; the relevant source blobs match the W2 worktree at head `42a9874ad1bf5bc75e294cfeeadc5b4cb261a1a1`.
- Owner route: `lib/features/accounting/accounting_page_advanced_assets.dart:4-29` requires `accountingManage` and calls `AccountingService.runDepreciationForAllAssets()` after confirmation.
- Service: `lib/core/services/accounting_service_fixed_assets.dart:282-298` dispatches the all-assets operation; `:374-443` inserts each `fixed_asset_depreciation` schedule row in the same transaction as its linked posted journal. The schedule row includes ID, asset, period, amount, accumulated/book values, journal ID and company scope.
- Sync mapping: `lib/core/services/local_database_service.dart:106-123` lists `phase8AccountingSnapshotTables`, and `lib/core/services/local_database_service_impl_02.dart:157-215` converts that mapping for snapshot apply and incremental export. Neither includes `fixed_asset_depreciation`; the schedule row therefore has no mapping in these accounting snapshot paths. Owner Decision 06 (`docs/runtime-audit/DECISIONS.md:71`) explicitly requires fixed assets and depreciation to sync among authorized same-company devices.

## Existing evidence and gap

The W2 candidate `test/runtime_audit_t01c_m01_w2_all_asset_depreciation_reversal_test.dart` is at commit `da9cd2d6ce1bd98dc71955fbaf01d31d7f69c6a1`, selector line 13, full-file SHA-256 `60a0e937b5b95612866fb7f53b78505130dfc4a04bbddbb6b2a526208213bec3`. Its fixture creates an asset, invokes the all-assets route, reads two schedule rows, exports the accounting snapshot and verifies that a journal entry and its two lines appear. It then tests linked journal reversal and preserves the local schedule row (test lines 24-45, 47-90, 115-164). It never asserts a `fixed_asset_depreciation` row in the exported payload or on a receiving device. This supports local posting/reversal only; it does not witness the sync axis.

The precise static concern is the missing snapshot/delta mapping for the indexed durable schedule row. This is a suspected implementation defect from source inspection, not an observed runtime failure. A future isolated witness needs an authorized source device and receiving device in the same company, an independently queried `fixed_asset_depreciation` row with its journal link and values, and an unauthorized/different-company receiver that remains unchanged. That requires the missing application sync mapping first; production changes are outside this review. Keep execution `NOT_RUN` and leave the central ledger untouched pending independent review.
