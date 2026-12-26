import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-ACC019-CROSS all-assets depreciation changes the fixed-asset report balance',
    () async {
      await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final assetAccount = await AccountingService.createAccount(
        code: 'M019921',
        name: 'M01 W2 report depreciation equipment',
        type: 'asset',
        normalBalance: 'debit',
        subtype: 'fixed_equipment',
      );
      await AccountingService.createFixedAsset(
        code: 'M01-W2-ACC019-CROSS',
        name: 'M01 W2 report depreciation equipment',
        category: 'equipment',
        acquisitionDate: DateTime.utc(2046, 1, 1),
        purchaseValue: 120,
        usefulLifeMonths: 3,
        assetAccountId: assetAccount.id,
        paymentAccountId: 'acc_cash',
        storeId: 'store-1',
        branchId: 'main',
      );
      final assetRow = await db.customSelect(
        "SELECT id, purchase_value FROM fixed_assets WHERE code = 'M01-W2-ACC019-CROSS'",
      ).getSingle();
      final assetId = assetRow.read<String>('id');
      expect((assetRow.data['purchase_value'] as num).toDouble(), 120);

      expect(
        await AccountingService.runDepreciationForAllAssets(
          throughDate: DateTime.utc(2046, 2, 28),
        ),
        2,
      );

      final persistedDepreciation = await db.customSelect(
        '''
        SELECT period_key, amount, accumulated_after, book_value_after
        FROM fixed_asset_depreciation
        WHERE asset_id = ? AND deleted_at = ''
        ORDER BY period_key
        ''',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).get();
      expect(persistedDepreciation, hasLength(2));
      expect(
        persistedDepreciation.map((row) => row.read<String>('period_key')),
        <String>['2046-01', '2046-02'],
      );
      expect(
        persistedDepreciation.map((row) => (row.data['amount'] as num).toDouble()),
        <double>[40, 40],
      );
      expect(
        (persistedDepreciation.last.data['book_value_after'] as num).toDouble(),
        40,
      );

      final reportRows = await AccountingService.listFixedAssets();
      final reportAsset = reportRows.singleWhere((item) => item.id == assetId);
      expect(reportAsset.name, 'M01 W2 report depreciation equipment');
      expect(reportAsset.balance, 40);
    },
  );
}
