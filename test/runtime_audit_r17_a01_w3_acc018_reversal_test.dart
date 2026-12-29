import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openDb() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

Future<String> _assetAccount() async => (await AccountingService.createAccount(
      code: 'R17-ACC018-ASSET',
      name: 'R17 depreciation equipment account',
      type: 'asset',
      normalBalance: 'debit',
      subtype: 'fixed_equipment',
    )).id;

Future<String> _createDepreciableAsset(String accountId, String code) async {
  await AccountingService.createFixedAsset(
    code: code,
    name: 'R17 depreciation asset $code',
    category: 'equipment',
    acquisitionDate: DateTime.utc(2026, 1, 1),
    purchaseValue: 240,
    usefulLifeMonths: 12,
    assetAccountId: accountId,
    paymentAccountId: 'acc_cash',
    storeId: 'r17-store',
    branchId: 'r17-branch',
  );
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT id FROM fixed_assets WHERE code = ?',
    variables: <Variable<Object>>[Variable<String>(code)],
  ).getSingle();
  return row.read<String>('id');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ACC-018 one-asset depreciation reversal links every installment once',
      () async {
    final db = await _openDb();
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
    });
    final assetId = await _createDepreciableAsset(
      await _assetAccount(),
      'R17-ACC018-REVERSAL',
    );
    expect(
      await AccountingService.runDepreciationForAsset(
        assetId: assetId,
        throughDate: DateTime.utc(2026, 2, 28),
      ),
      2,
    );
    final sourceRows = await db.customSelect(
      '''
        SELECT id, journal_entry_id FROM fixed_asset_depreciation
        WHERE asset_id = ? AND deleted_at = '' ORDER BY period_key
        ''',
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).get();
    expect(sourceRows, hasLength(2));

    expect(
      await AccountingService.reverseAssetDepreciation(
        assetId: assetId,
        reason: 'R17 depreciation correction',
        createdBy: 'r17-accountant',
      ),
      2,
    );
    final preservedRows = await db.customSelect(
      '''
        SELECT id, journal_entry_id, deleted_at FROM fixed_asset_depreciation
        WHERE asset_id = ? ORDER BY period_key
        ''',
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).get();
    expect(preservedRows, hasLength(2));
    expect(preservedRows.every((row) => row.read<String>('deleted_at').isNotEmpty),
        isTrue);
    for (final row in preservedRows) {
      final originalId = row.read<String>('journal_entry_id');
      final original = await db.customSelect(
        'SELECT status FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(originalId)],
      ).getSingle();
      expect(original.read<String>('status'), 'reversed');
      final linked = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reversed_entry_id = ? AND status = 'posted'",
        variables: <Variable<Object>>[Variable<String>(originalId)],
      ).get();
      expect(linked, hasLength(1));
    }
    final totals = await db.customSelect(
      '''
        SELECT
          (SELECT COALESCE(SUM(amount), 0) FROM fixed_asset_depreciation WHERE asset_id = ?) AS schedule_amount,
          (SELECT COALESCE(SUM(jl.debit), 0) FROM journal_lines jl JOIN journal_entries je ON je.id = jl.entry_id
             WHERE je.reversed_entry_id IN (
               SELECT journal_entry_id FROM fixed_asset_depreciation WHERE asset_id = ?)) AS inverse_debit,
          (SELECT COALESCE(SUM(jl.credit), 0) FROM journal_lines jl JOIN journal_entries je ON je.id = jl.entry_id
             WHERE je.reversed_entry_id IN (
               SELECT journal_entry_id FROM fixed_asset_depreciation WHERE asset_id = ?)) AS inverse_credit
        ''',
      variables: <Variable<Object>>[
        Variable<String>(assetId),
        Variable<String>(assetId),
        Variable<String>(assetId),
      ],
    ).getSingle();
    expect(totals.read<double>('schedule_amount'), 40);
    expect(totals.read<double>('inverse_debit'), 40);
    expect(totals.read<double>('inverse_credit'), 40);
    final audit = await db.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'reverse_fixed_asset_depreciation' AND reference_id = ?",
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).getSingle();
    expect(audit.read<int>('n'), 2);
    final restoredAsset = (await AccountingService.listFixedAssets())
        .singleWhere((row) => row.id == assetId);
    expect(restoredAsset.balance, 240);

    expect(
      await AccountingService.reverseAssetDepreciation(
        assetId: assetId,
        reason: 'R17 depreciation correction',
        createdBy: 'r17-accountant',
      ),
      0,
    );
    final allInverses = await db.customSelect(
      '''
        SELECT COUNT(*) AS n FROM journal_entries
        WHERE reversed_entry_id IN (
          SELECT journal_entry_id FROM fixed_asset_depreciation WHERE asset_id = ?)
        ''',
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).getSingle();
    expect(allInverses.read<int>('n'), 2);

    // The active-row partial index and runner query both allow a deliberate
    // new depreciation run after the prior schedule has been compensated.
    expect(
      await AccountingService.runDepreciationForAsset(
        assetId: assetId,
        throughDate: DateTime.utc(2026, 2, 28),
      ),
      2,
    );
    final depreciatedAsset = (await AccountingService.listFixedAssets())
        .singleWhere((row) => row.id == assetId);
    expect(depreciatedAsset.balance, 200);
  });

  test('ACC-018 reversal refuses a closed period without changing schedule',
      () async {
    final db = await _openDb();
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
    });
    final assetId = await _createDepreciableAsset(
      await _assetAccount(),
      'R17-ACC018-CLOSED',
    );
    await AccountingService.runDepreciationForAsset(
      assetId: assetId,
      throughDate: DateTime.utc(2026, 1, 31),
    );
    final now = DateTime.now().toUtc();
    await db.customInsert(
      '''
        INSERT INTO accounting_periods
          (id, name, start_date, end_date, status, created_at, updated_at,
           store_id, branch_id)
        VALUES (?, ?, ?, ?, 'closed', ?, ?, ?, ?)
        ''',
      variables: <Variable<Object>>[
        const Variable<String>('r17-acc018-closed-period'),
        const Variable<String>('R17 closed period'),
        Variable<String>(now.subtract(const Duration(days: 1)).toIso8601String()),
        Variable<String>(now.add(const Duration(days: 1)).toIso8601String()),
        Variable<String>(now.toIso8601String()),
        Variable<String>(now.toIso8601String()),
        const Variable<String>('r17-store'),
        const Variable<String>('r17-branch'),
      ],
    );

    await expectLater(
      AccountingService.reverseAssetDepreciation(
        assetId: assetId,
        reason: 'R17 closed period refusal',
      ),
      throwsStateError,
    );
    final schedule = await db.customSelect(
      "SELECT deleted_at, journal_entry_id FROM fixed_asset_depreciation WHERE asset_id = ? AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).get();
    expect(schedule, hasLength(1));
    final original = await db.customSelect(
      'SELECT status FROM journal_entries WHERE id = ?',
      variables: <Variable<Object>>[
        Variable<String>(schedule.single.read<String>('journal_entry_id')),
      ],
    ).getSingle();
    expect(original.read<String>('status'), 'posted');
    final inverses = await db.customSelect(
      "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'fixed_asset_depreciation_reversal'",
    ).getSingle();
    expect(inverses.read<int>('n'), 0);
  });
}
