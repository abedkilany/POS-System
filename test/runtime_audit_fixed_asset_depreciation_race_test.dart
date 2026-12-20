import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(() async {
    await SqliteMigrationManager.resetForTesting();
    await database.close();
  });

  test(
    'parallel single and all-asset depreciation runs never exceed purchase value',
    () async {
      final assetAccount = await AccountingService.createAccount(
        code: '9974',
        name: 'R25 depreciation fixture equipment',
        type: 'asset',
        normalBalance: 'debit',
        subtype: 'fixed_equipment',
      );
      await AccountingService.createFixedAsset(
        code: 'R25-FA-01',
        name: 'R25 three-month asset',
        category: 'equipment',
        acquisitionDate: DateTime.utc(2026, 1, 1),
        purchaseValue: 100,
        usefulLifeMonths: 3,
        assetAccountId: assetAccount.id,
        paymentAccountId: 'acc_cash',
        storeId: 'store-r25',
        branchId: 'branch-r25',
      );
      final asset = await database.customSelect(
        "SELECT id FROM fixed_assets WHERE code = 'R25-FA-01'",
      ).getSingle();
      final assetId = asset.data['id'].toString();
      final throughDate = DateTime.utc(2026, 3, 15);

      final postedCounts = await Future.wait<int>(<Future<int>>[
        AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: throughDate,
          createdBy: 'r25-audit-single',
        ),
        AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: throughDate,
          createdBy: 'r25-audit-single-race',
        ),
        AccountingService.runDepreciationForAllAssets(
          throughDate: throughDate,
          createdBy: 'r25-audit-all',
        ),
      ]);

      expect(postedCounts.fold<int>(0, (sum, count) => sum + count), 3);
      final depreciationRows = await database.customSelect(
        '''
        SELECT period_key, amount, accumulated_after, book_value_after,
               journal_entry_id
        FROM fixed_asset_depreciation
        WHERE asset_id = ? AND deleted_at = ''
        ORDER BY period_key
        ''',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).get();
      expect(depreciationRows, hasLength(3));
      expect(
        depreciationRows.map((row) => row.data['period_key']).toList(),
        <String>['2026-01', '2026-02', '2026-03'],
      );
      expect(
        depreciationRows
            .fold<double>(
              0,
              (sum, row) => sum + (row.data['amount'] as num).toDouble(),
            ),
        closeTo(100, 0.000001),
      );
      expect(
        depreciationRows
            .map((row) => (row.data['accumulated_after'] as num).toDouble())
            .toList(),
        <double>[33.33, 66.66, 100],
      );
      expect(
        depreciationRows
            .map((row) => (row.data['book_value_after'] as num).toDouble())
            .toList(),
        <double>[66.67, 33.34, 0],
      );

      final defaultAccounts = await AccountingService.readDefaultAccountMap();
      final expenseAccount =
          defaultAccounts['default_depreciation_expense_account_id']!;
      final accumulatedAccount =
          defaultAccounts['default_accumulated_depreciation_account_id']!;
      final journalRows = await database.customSelect(
        '''
        SELECT jl.account_id, SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
        FROM journal_entries je
        INNER JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'fixed_asset_depreciation'
          AND je.status = 'posted' AND je.deleted_at = ''
          AND je.id IN (?, ?, ?)
        GROUP BY jl.account_id
        ''',
        variables: <Variable<Object>>[
          for (final row in depreciationRows)
            Variable<String>(row.data['journal_entry_id'].toString()),
        ],
      ).get();
      expect(journalRows, hasLength(2));
      final expenseRow =
          journalRows.singleWhere((row) => row.data['account_id'] == expenseAccount);
      final accumulatedRow = journalRows.singleWhere(
        (row) => row.data['account_id'] == accumulatedAccount,
      );
      expect((expenseRow.data['debit'] as num).toDouble(), 100);
      expect((expenseRow.data['credit'] as num).toDouble(), 0);
      expect((accumulatedRow.data['debit'] as num).toDouble(), 0);
      expect((accumulatedRow.data['credit'] as num).toDouble(), 100);
      expect(
        await AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: throughDate,
        ),
        0,
      );
    },
  );
}
