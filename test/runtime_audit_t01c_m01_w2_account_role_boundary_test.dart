import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('account role rejects a blank account ID without changing its binding', () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
    addTearDown(() async {
      await SqliteMigrationManager.resetForTesting();
      await db.close();
    });

    final before = await AccountingService.resolveAccountRole('accounts_receivable');
    expect(before, isNotEmpty);
    await expectLater(
      AccountingService.updateAccountRole(
        roleKey: 'accounts_receivable',
        accountId: '   ',
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(await AccountingService.resolveAccountRole('accounts_receivable'),
        before);
  });
}
