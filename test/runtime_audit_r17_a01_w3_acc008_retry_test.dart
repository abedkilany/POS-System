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

  test('ACC-008 cash location request replay is one location, account and audit',
      () async {
    final db = await _openDb();
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
    });

    Future<void> create() => AccountingService.createCashLocation(
          name: 'R17 retry drawer',
          type: 'cash_drawer',
          code: 'R17-A01-W3-ACC008',
          notes: 'stable retry payload',
          storeId: 'r17-store',
          branchId: 'r17-branch',
          deviceId: 'r17-device',
        );

    await Future.wait(<Future<void>>[create(), create()]);

    final locations = await db.customSelect(
      "SELECT id, account_id FROM cash_locations WHERE code = 'R17-A01-W3-ACC008' AND deleted_at = ''",
    ).get();
    expect(locations, hasLength(1));
    final accountId = locations.single.read<String>('account_id');
    final accounts = await db.customSelect(
      'SELECT COUNT(*) AS n FROM accounts WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(accountId)],
    ).getSingle();
    expect(accounts.read<int>('n'), 1);
    final audit = await db.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'create_cash_location' AND entity_id = ?",
      variables: <Variable<Object>>[Variable<String>(locations.single.read<String>('id'))],
    ).getSingle();
    expect(audit.read<int>('n'), 1);

    await expectLater(
      AccountingService.createCashLocation(
        name: 'Different intent',
        type: 'cash_drawer',
        code: 'R17-A01-W3-ACC008',
        notes: 'stable retry payload',
        storeId: 'r17-store',
        branchId: 'r17-branch',
        deviceId: 'r17-device',
      ),
      throwsStateError,
    );
    final afterConflict = await db.customSelect(
      "SELECT COUNT(*) AS n FROM cash_locations WHERE code = 'R17-A01-W3-ACC008' AND deleted_at = ''",
    ).getSingle();
    expect(afterConflict.read<int>('n'), 1);
  });

  test('ACC-008 separate no-code requests receive separate identities', () async {
    final db = await _openDb();
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
    });

    await AccountingService.createCashLocation(
      name: 'R17 intentional first',
      type: 'other',
    );
    await AccountingService.createCashLocation(
      name: 'R17 intentional second',
      type: 'other',
    );
    final rows = await db.customSelect(
      "SELECT COUNT(*) AS n FROM cash_locations WHERE name LIKE 'R17 intentional %' AND deleted_at = ''",
    ).getSingle();
    expect(rows.read<int>('n'), 2);
  });
}
