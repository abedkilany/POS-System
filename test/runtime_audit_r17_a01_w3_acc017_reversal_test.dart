import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'support/test_business_session_context.dart';

Future<VentioDriftDatabase> _openDb() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

Future<String> _assetAccount() async => (await AccountingService.createAccount(
      code: 'R17-ACC017-ASSET',
      name: 'R17 equipment asset account',
      type: 'asset',
      normalBalance: 'debit',
      subtype: 'fixed_equipment',
    )).id;

Future<String> _createAsset(
  String accountId,
  String code, {
  bool paidFromCashDrawer = false,
  int usefulLifeMonths = 0,
}) async {
  await AccountingService.createFixedAsset(
    code: code,
    name: 'R17 asset $code',
    category: 'equipment',
    acquisitionDate: DateTime.utc(2026, 6, 1),
    purchaseValue: 200,
    usefulLifeMonths: usefulLifeMonths,
    assetAccountId: accountId,
    paymentAccountId: paidFromCashDrawer ? '' : 'acc_cash',
    paidFromCashDrawer: paidFromCashDrawer,
    storeId: 'r17-store',
    branchId: 'r17-branch',
    deviceId: const TestBusinessSessionContext().deviceId,
  );
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT id FROM fixed_assets WHERE code = ?',
    variables: <Variable<Object>>[Variable<String>(code)],
  ).getSingle();
  return row.read<String>('id');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ACC-017 noncash acquisition reversal preserves linked journal history',
      () async {
    final db = await _openDb();
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
    });
    final accountId = await _assetAccount();
    final assetId = await _createAsset(accountId, 'R17-ACC017-NONCASH');
    final original = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reference_type = 'fixed_asset' AND reference_id = ? AND status = 'posted'",
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).getSingle();
    final originalId = original.read<String>('id');

    expect(
      await AccountingService.reverseFixedAssetAcquisition(
        assetId: assetId,
        reason: 'R17 correction before depreciation',
      ),
      isTrue,
    );
    final asset = await db.customSelect(
      'SELECT status, deleted_at FROM fixed_assets WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).getSingle();
    expect(asset.read<String>('status'), 'inactive');
    expect(asset.read<String>('deleted_at'), isEmpty);
    final originalAfter = await db.customSelect(
      'SELECT status FROM journal_entries WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(originalId)],
    ).getSingle();
    expect(originalAfter.read<String>('status'), 'reversed');
    final inverse = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reversed_entry_id = ? AND status = 'posted'",
      variables: <Variable<Object>>[Variable<String>(originalId)],
    ).getSingle();
    final originalLines = await db.customSelect(
      'SELECT debit, credit FROM journal_lines WHERE entry_id = ?',
      variables: <Variable<Object>>[Variable<String>(originalId)],
    ).get();
    final inverseLines = await db.customSelect(
      'SELECT debit, credit FROM journal_lines WHERE entry_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(inverse.read<String>('id')),
      ],
    ).get();
    double total(List<TypedResult> rows, String field) => rows.fold<double>(
          0,
          (sum, row) => sum + (row.data[field] as num).toDouble(),
        );
    expect(total(originalLines, 'debit'), 200);
    expect(total(inverseLines, 'credit'), 200);
    expect(total(inverseLines, 'debit'), total(originalLines, 'credit'));
    expect(
      await AccountingService.reverseFixedAssetAcquisition(
        assetId: assetId,
        reason: 'R17 correction before depreciation',
      ),
      isFalse,
    );
    final reversals = await db.customSelect(
      'SELECT COUNT(*) AS n FROM journal_entries WHERE reversed_entry_id = ?',
      variables: <Variable<Object>>[Variable<String>(originalId)],
    ).getSingle();
    expect(reversals.read<int>('n'), 1);
    final audits = await db.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE entity_type = 'fixed_asset' AND entity_id = ? AND action IN ('create_fixed_asset', 'reverse_fixed_asset_acquisition')",
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).getSingle();
    expect(audits.read<int>('n'), 2);
  });

  test('ACC-017 cash acquisition reversal compensates ledger and drawer once',
      () async {
    final db = await _openDb();
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
    });
    final authorization = const TestBusinessSessionContext();
    await AccountingService.createCashLocation(
      name: 'R17 fixed asset drawer',
      type: 'cash_drawer',
      code: 'R17-ACC017-DRAWER',
      accountId: 'acc_cash',
      storeId: 'r17-store',
      branchId: 'r17-branch',
      deviceId: authorization.deviceId,
    );
    final location = await db.customSelect(
      "SELECT id FROM cash_locations WHERE code = 'R17-ACC017-DRAWER'",
    ).getSingle();
    await AccountingService.openCashDrawer(
      authorization: authorization,
      drawerNo: 'R17-ACC017-SHIFT',
      openingBalance: 100,
      cashLocationId: location.read<String>('id'),
      openedBy: 'r17-reversal-test',
      deviceId: authorization.deviceId,
      storeId: 'r17-store',
      branchId: 'r17-branch',
    );
    final assetAccountId = await _assetAccount();
    final assetId = await _createAsset(
      assetAccountId,
      'R17-ACC017-CASH',
      paidFromCashDrawer: true,
    );
    final operation = await db.customSelect(
      'SELECT id, journal_entry_id FROM cash_operations WHERE id = ?',
      variables: <Variable<Object>>[
        Variable<String>('cashop_fixed_asset_$assetId'),
      ],
    ).getSingle();
    final originalEntryId = operation.read<String>('journal_entry_id');
    final originalLedger = await db.customSelect(
      "SELECT id, direction FROM cash_ledger_transactions WHERE reference_type = 'fixed_asset' AND reference_id = ? AND reversal_of_id = ''",
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).getSingle();

    expect(
      await AccountingService.reverseFixedAssetAcquisition(
        assetId: assetId,
        reason: 'R17 return before depreciation',
        createdBy: 'r17-reversal-test',
        deviceId: authorization.deviceId,
      ),
      isTrue,
    );
    final operationAfter = await db.customSelect(
      'SELECT status FROM cash_operations WHERE id = ?',
      variables: <Variable<Object>>[
        Variable<String>(operation.read<String>('id')),
      ],
    ).getSingle();
    expect(operationAfter.read<String>('status'), 'reversed');
    final ledgerRows = await db.customSelect(
      'SELECT direction, amount, reversal_of_id FROM cash_ledger_transactions WHERE reference_id = ? ORDER BY created_at',
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).get();
    expect(ledgerRows, hasLength(2));
    final inverseLedger = ledgerRows.singleWhere(
        (row) => row.read<String>('reversal_of_id').isNotEmpty);
    expect(inverseLedger.read<String>('reversal_of_id'),
        originalLedger.read<String>('id'));
    expect(inverseLedger.read<String>('direction'), 'in');
    expect(inverseLedger.read<double>('amount'), 200);
    final cash = await db.customSelect(
      'SELECT current_balance FROM cash_locations WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(location.read<String>('id'))],
    ).getSingle();
    expect(cash.read<double>('current_balance'), 100);
    final inverseEntry = await db.customSelect(
      'SELECT id FROM journal_entries WHERE reversed_entry_id = ?',
      variables: <Variable<Object>>[Variable<String>(originalEntryId)],
    ).getSingle();
    expect(inverseEntry.read<String>('id'), isNotEmpty);
    expect(
      await AccountingService.reverseFixedAssetAcquisition(
        assetId: assetId,
        reason: 'R17 return before depreciation',
        createdBy: 'r17-reversal-test',
        deviceId: authorization.deviceId,
      ),
      isFalse,
    );
    final ledgerCount = await db.customSelect(
      'SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE reference_id = ?',
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).getSingle();
    expect(ledgerCount.read<int>('n'), 2);
  });

  test('ACC-017 reversal blocks depreciation and closed accounting periods',
      () async {
    final db = await _openDb();
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
    });
    final accountId = await _assetAccount();
    final depreciatedId = await _createAsset(
      accountId,
      'R17-ACC017-DEPRECIATED',
      usefulLifeMonths: 12,
    );
    final posted = await AccountingService.runDepreciationForAsset(
      assetId: depreciatedId,
      throughDate: DateTime.utc(2026, 6, 30),
    );
    expect(posted, greaterThan(0));
    await expectLater(
      AccountingService.reverseFixedAssetAcquisition(
        assetId: depreciatedId,
        reason: 'R17 cannot reverse after depreciation',
      ),
      throwsStateError,
    );

    final closedPeriodAssetId = await _createAsset(
      accountId,
      'R17-ACC017-CLOSED-PERIOD',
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
        const Variable<String>('r17-acc017-closed-period'),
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
      AccountingService.reverseFixedAssetAcquisition(
        assetId: closedPeriodAssetId,
        reason: 'R17 closed period refusal',
      ),
      throwsStateError,
    );
    final assets = await db.customSelect(
      '''
        SELECT id, status FROM fixed_assets
        WHERE id IN (?, ?) ORDER BY id
        ''',
      variables: <Variable<Object>>[
        Variable<String>(depreciatedId),
        Variable<String>(closedPeriodAssetId),
      ],
    ).get();
    expect(assets, hasLength(2));
    expect(assets.every((row) => row.read<String>('status') == 'active'), isTrue);
    final reversals = await db.customSelect(
      "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'fixed_asset_reversal'",
    ).getSingle();
    expect(reversals.read<int>('n'), 0);
  });
}
