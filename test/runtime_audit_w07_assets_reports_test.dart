import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openW07Database() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

var _w07AccountSequence = 0;

Future<String> _w07AssetAccount() async {
  _w07AccountSequence += 1;
  final account = await AccountingService.createAccount(
    code: 'W07${9900 + _w07AccountSequence}',
    name: 'W07 equipment asset $_w07AccountSequence',
    type: 'asset',
    normalBalance: 'debit',
    subtype: 'fixed_equipment',
  );
  return account.id;
}

Future<String> _w07CreateAsset(
  VentioDriftDatabase database, {
  required String code,
  double value = 100,
  int lifeMonths = 3,
}) async {
  final accountId = await _w07AssetAccount();
  await AccountingService.createFixedAsset(
    code: code,
    name: 'W07 test equipment',
    category: 'equipment',
    acquisitionDate: DateTime.utc(2026, 1, 1),
    purchaseValue: value,
    usefulLifeMonths: lifeMonths,
    assetAccountId: accountId,
    paymentAccountId: 'acc_cash',
    storeId: 'w07-store',
    branchId: 'w07-branch',
  );
  final row = await database.customSelect(
    'SELECT id FROM fixed_assets WHERE code = ?',
    variables: <Variable<Object>>[Variable<String>(code)],
  ).getSingle();
  return row.data['id'].toString();
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'AUD-T01C-W07-ACC017 acquisition writes the asset and balanced journal',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetAccountId = await _w07AssetAccount();
      await AccountingService.createFixedAsset(
        code: 'W07-FA-017',
        name: 'W07 calibrated press',
        category: 'equipment',
        acquisitionDate: DateTime.utc(2026, 1, 15),
        purchaseValue: 125.50,
        usefulLifeMonths: 5,
        assetAccountId: assetAccountId,
        paymentAccountId: 'acc_cash',
        storeId: 'w07-store',
        branchId: 'w07-branch',
      );

      final asset = await database.customSelect(
        "SELECT id, purchase_value, useful_life_months, status FROM fixed_assets WHERE code = 'W07-FA-017'",
      ).getSingle();
      expect((asset.data['purchase_value'] as num).toDouble(), 125.50);
      expect(asset.data['useful_life_months'], 5);
      expect(asset.data['status'], 'active');
      final posting = await database.customSelect(
        '''SELECT jl.account_id, SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
           FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
           WHERE je.reference_type = 'fixed_asset' AND je.reference_id = ?
             AND je.status = 'posted' AND je.deleted_at = ''
           GROUP BY jl.account_id ORDER BY jl.account_id''',
        variables: <Variable<Object>>[
          Variable<String>(asset.data['id'].toString()),
        ],
      ).get();
      expect(posting, hasLength(2));
      final debit = posting.singleWhere(
        (row) => row.data['account_id'] == assetAccountId,
      );
      expect((debit.data['debit'] as num).toDouble(), 125.50);
      expect((debit.data['credit'] as num).toDouble(), 0);
      expect(
        posting.fold<double>(
          0,
          (sum, row) => sum + (row.data['credit'] as num).toDouble(),
        ),
        125.50,
      );
    },
  );

  test(
    'AUD-T01C-W07-ACC017 nonpositive purchase is rejected without persistence',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetAccountId = await _w07AssetAccount();
      await expectLater(
        AccountingService.createFixedAsset(
          code: 'W07-FA-BAD',
          name: 'Invalid asset',
          category: 'equipment',
          acquisitionDate: DateTime.utc(2026, 1, 1),
          purchaseValue: 0,
          assetAccountId: assetAccountId,
          paymentAccountId: 'acc_cash',
        ),
        throwsArgumentError,
      );
      final rows = await database.customSelect(
        "SELECT (SELECT COUNT(*) FROM fixed_assets WHERE code = 'W07-FA-BAD') AS assets, (SELECT COUNT(*) FROM journal_entries WHERE reference_type = 'fixed_asset') AS journals",
      ).getSingle();
      expect(rows.data['assets'], 0);
      expect(rows.data['journals'], 0);
    },
  );

  test(
    'AUD-T01C-W07-ACC018 concurrent depreciation caps each month at remaining cost',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-018',
        value: 100,
        lifeMonths: 3,
      );
      final through = DateTime.utc(2026, 3, 15);
      final counts = await Future.wait<int>(<Future<int>>[
        AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: through,
          createdBy: 'w07-first',
        ),
        AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: through,
          createdBy: 'w07-race',
        ),
        AccountingService.runDepreciationForAllAssets(
          throughDate: through,
          createdBy: 'w07-all',
        ),
      ]);
      expect(counts.fold<int>(0, (sum, value) => sum + value), 3);
      final rows = await database.customSelect(
        '''SELECT period_key, amount, accumulated_after, book_value_after
           FROM fixed_asset_depreciation WHERE asset_id = ? AND deleted_at = ''
           ORDER BY period_key''',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).get();
      expect(rows.map((row) => row.data['period_key']).toList(),
          <String>['2026-01', '2026-02', '2026-03']);
      // Independent equal-month allocation: 100 / 3, rounded to cents, with
      // the last installment absorbing the two-cent rounding remainder.
      expect(rows.map((row) => (row.data['amount'] as num).toDouble()).toList(),
          <double>[33.33, 33.33, 33.34]);
      expect(
        rows.map((row) => (row.data['book_value_after'] as num).toDouble()).toList(),
        <double>[66.67, 33.34, 0],
      );
      final depreciationPosting = await database.customSelect(
        '''SELECT SUM(jl.debit) AS debits, SUM(jl.credit) AS credits
           FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
           WHERE je.reference_type = 'fixed_asset_depreciation'
             AND je.status = 'posted' AND je.deleted_at = ''
             AND je.store_id = 'w07-store' AND je.branch_id = 'w07-branch' ''',
      ).getSingle();
      expect((depreciationPosting.data['debits'] as num).toDouble(), 100);
      expect((depreciationPosting.data['credits'] as num).toDouble(), 100);
      expect(
        await AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: through,
        ),
        0,
      );
    },
  );

  test(
    'AUD-T01C-W07-ACC019 future and zero-life assets receive no depreciation',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final futureAssetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-FUTURE',
        value: 60,
        lifeMonths: 3,
      );
      final noLifeAssetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-NOLIFE',
        value: 60,
        lifeMonths: 0,
      );
      expect(futureAssetId, isNotEmpty);
      expect(noLifeAssetId, isNotEmpty);
      expect(
        await AccountingService.runDepreciationForAllAssets(
          throughDate: DateTime.utc(2025, 12, 31),
        ),
        0,
      );
      final rows = await database.customSelect(
        'SELECT COUNT(*) AS n FROM fixed_asset_depreciation',
      ).getSingle();
      expect(rows.data['n'], 0);
    },
  );

  test(
    'AUD-T01C-W07-ACC018 depreciation journal and schedule fail atomically',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-018-ATOMIC',
      );
      await database.customStatement('''
        CREATE TRIGGER w07_reject_depreciation
        BEFORE INSERT ON fixed_asset_depreciation
        BEGIN SELECT RAISE(ABORT, 'w07 injected schedule failure'); END
      ''');

      await expectLater(
        AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: DateTime.utc(2026, 1, 31),
        ),
        throwsA(isA<Object>()),
      );
      final persisted = await database.customSelect(
        '''SELECT
             (SELECT COUNT(*) FROM fixed_asset_depreciation WHERE asset_id = ?) AS schedules,
             (SELECT COUNT(*) FROM journal_entries
               WHERE reference_type = 'fixed_asset_depreciation') AS journals''',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).getSingle();
      expect(persisted.data['schedules'], 0);
      expect(persisted.data['journals'], 0);
    },
  );

  test(
    'AUD-T01C-W07-ACC019 all-asset failure leaves no partial depreciation rows',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      await _w07CreateAsset(database, code: 'W07-FA-019-ATOMIC-A');
      await _w07CreateAsset(database, code: 'W07-FA-019-ATOMIC-B');
      await database.customStatement('''
        CREATE TRIGGER w07_reject_any_depreciation
        BEFORE INSERT ON fixed_asset_depreciation
        BEGIN SELECT RAISE(ABORT, 'w07 injected schedule failure'); END
      ''');

      await expectLater(
        AccountingService.runDepreciationForAllAssets(
          throughDate: DateTime.utc(2026, 1, 31),
        ),
        throwsA(isA<Object>()),
      );
      final persisted = await database.customSelect(
        '''SELECT
             (SELECT COUNT(*) FROM fixed_asset_depreciation) AS schedules,
             (SELECT COUNT(*) FROM journal_entries
               WHERE reference_type = 'fixed_asset_depreciation') AS journals''',
      ).getSingle();
      expect(persisted.data['schedules'], 0);
      expect(persisted.data['journals'], 0);
    },
  );
}
