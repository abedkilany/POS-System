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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ACC-010 request replay does not duplicate or reclaim a superseded default',
      () async {
    final db = await _openDb();
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
    });

    Future<void> create(String requestId, {String name = 'R17 card'}) =>
        AccountingService.createPaymentAccount(
          name: name,
          type: 'card',
          accountId: 'acc_cash',
          requestId: requestId,
          isDefault: true,
          notes: 'R17 stable request',
          storeId: 'r17-store',
          branchId: 'r17-branch',
        );

    await create('r17-a01-w3-acc010-first');
    await create('r17-a01-w3-acc010-first');
    await create('r17-a01-w3-acc010-replacement', name: 'R17 replacement');
    await create('r17-a01-w3-acc010-first');
    await create('r17-a01-w3-acc010-distinct');

    final rows = await db.customSelect(
      "SELECT id, name, is_default FROM payment_accounts WHERE name LIKE 'R17 %' AND deleted_at = '' ORDER BY id",
    ).get();
    expect(rows, hasLength(3));
    final first = rows.singleWhere(
        (row) => row.read<String>('id') == 'payacc_r17-a01-w3-acc010-first');
    expect(first.read<int>('is_default'), 0);
    final replacement = rows.singleWhere((row) =>
        row.read<String>('id') == 'payacc_r17-a01-w3-acc010-replacement');
    expect(replacement.read<int>('is_default'), 1);
    final audit = await db.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'create_payment_account' AND entity_type = 'payment_account'",
    ).getSingle();
    expect(audit.read<int>('n'), 3);

    await expectLater(
      AccountingService.createPaymentAccount(
        name: 'Conflicting payload',
        type: 'card',
        accountId: 'acc_cash',
        requestId: 'r17-a01-w3-acc010-replacement',
        isDefault: true,
        notes: 'R17 stable request',
        storeId: 'r17-store',
        branchId: 'r17-branch',
      ),
      throwsStateError,
    );
  });
}
