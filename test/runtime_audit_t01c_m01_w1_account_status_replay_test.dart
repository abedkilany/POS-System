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
    'replaying the same account deactivation keeps one inactive row',
    () async {
      addTearDown(database.close);
      final account = await AccountingService.createAccount(
        code: 'W1-STATUS-REPLAY',
        name: 'W1 account status replay fixture',
        type: 'expense',
        normalBalance: 'debit',
      );
      final before = await database.customSelect(
        'SELECT id, is_active, version FROM accounts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(account.id)],
      ).getSingle();
      expect(before.read<int>('is_active'), 1);

      await AccountingService.setAccountActive(
        accountId: account.id,
        active: false,
      );
      await AccountingService.setAccountActive(
        accountId: account.id,
        active: false,
      );

      final after = await database.customSelect(
        'SELECT id, is_active, version FROM accounts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(account.id)],
      ).get();
      expect(after, hasLength(1));
      expect(after.single.read<String>('id'), account.id);
      expect(after.single.read<int>('is_active'), 0);
      expect(after.single.read<int>('version'), before.read<int>('version') + 2);
    },
  );
}
