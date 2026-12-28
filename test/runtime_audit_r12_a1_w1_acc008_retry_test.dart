import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  late VentioDriftDatabase db;

  setUp(() async {
    db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
  });

  tearDown(() async {
    await db.close();
    await SqliteMigrationManager.resetForTesting();
  });

  test('replaying cash location creation with the same code is a no-op', () async {
    Future<void> create() => AccountingService.createCashLocation(
          name: 'R12 cash drawer',
          type: 'cash_drawer',
          code: 'R12-ACC008-DRAWER',
          accountId: 'acc_cash',
          paymentAccountId: 'payment-cash',
          isDefault: false,
          notes: 'same request',
          storeId: 'r12-store',
          branchId: 'r12-branch',
          deviceId: 'r12-device',
        );

    await create();
    final first = await db.customSelect(
      "SELECT id, created_at FROM cash_locations WHERE code = 'R12-ACC008-DRAWER'",
    ).getSingle();
    final firstAuditCount = await db.customSelect(
      "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'cash_location' AND entity_id = ? AND action = 'create_cash_location'",
      variables: <Variable<Object>>[Variable<String>(first.read<String>('id'))],
    ).getSingle();

    await create();

    final count = await db.customSelect(
      "SELECT COUNT(*) AS count FROM cash_locations WHERE code = 'R12-ACC008-DRAWER' AND deleted_at = ''",
    ).getSingle();
    final replayAuditCount = await db.customSelect(
      "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'cash_location' AND entity_id = ? AND action = 'create_cash_location'",
      variables: <Variable<Object>>[Variable<String>(first.read<String>('id'))],
    ).getSingle();
    final replayed = await db.customSelect(
      "SELECT id, created_at FROM cash_locations WHERE code = 'R12-ACC008-DRAWER'",
    ).getSingle();

    expect(count.read<int>('count'), 1);
    expect(replayed.read<String>('id'), first.read<String>('id'));
    expect(replayed.read<String>('created_at'), first.read<String>('created_at'));
    expect(firstAuditCount.read<int>('count'), 1);
    expect(replayAuditCount.read<int>('count'), 1);
  });
}
