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
    'replaying account creation with the same code leaves one durable account',
    () async {
      addTearDown(database.close);
      final first = await AccountingService.createAccount(
        code: 'W1-REPLAY-ACC',
        name: 'W1 account replay fixture',
        type: 'expense',
        normalBalance: 'debit',
      );
      await expectLater(
        AccountingService.createAccount(
          code: 'W1-REPLAY-ACC',
          name: 'W1 account replay fixture',
          type: 'expense',
          normalBalance: 'debit',
        ),
        throwsStateError,
      );

      final rows = await database.customSelect(
        "SELECT id, code, name, is_active FROM accounts WHERE code = 'W1-REPLAY-ACC'",
      ).get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('id'), first.id);
      expect(rows.single.read<String>('code'), 'W1-REPLAY-ACC');
      expect(rows.single.read<String>('name'), 'W1 account replay fixture');
      expect(rows.single.read<int>('is_active'), 1);
    },
  );
}
