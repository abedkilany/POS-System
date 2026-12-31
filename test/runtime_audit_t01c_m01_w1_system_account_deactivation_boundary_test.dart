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

  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'deactivating a system account is rejected without changing its durable state',
    () async {
      addTearDown(database.close);
      final before = await database.customSelect(
        'SELECT id, is_system, is_active, version FROM accounts WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>('acc_cash')],
      ).getSingle();
      expect(before.read<int>('is_system'), 1);
      expect(before.read<int>('is_active'), 1);

      await expectLater(
        AccountingService.setAccountActive(
          accountId: 'acc_cash',
          active: false,
        ),
        throwsStateError,
      );

      final after = await database.customSelect(
        'SELECT id, is_system, is_active, version FROM accounts WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>('acc_cash')],
      ).getSingle();
      expect(after.read<String>('id'), 'acc_cash');
      expect(after.read<int>('is_system'), 1);
      expect(after.read<int>('is_active'), before.read<int>('is_active'));
      expect(after.read<int>('version'), before.read<int>('version'));
    },
  );
}
