import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/accounting/accounting_account_role.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replaying the same account role update retains one setting row', () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
    addTearDown(() async {
      await SqliteMigrationManager.resetForTesting();
      await db.close();
    });

    final role = AccountingAccountRole.byKey('accounts_receivable')!;
    final account = await AccountingService.createAccount(
      code: 'M01W2-ROLE-REPLAY',
      name: 'M01 W2 role replay target',
      type: 'asset',
      normalBalance: 'debit',
    );
    await AccountingService.updateAccountRole(
      roleKey: role.key,
      accountId: account.id,
    );
    await AccountingService.updateAccountRole(
      roleKey: role.key,
      accountId: account.id,
    );

    final setting = await db.customSelect(
      'SELECT account_id FROM accounting_settings WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(role.settingKey)],
    ).get();
    expect(setting, hasLength(1));
    expect(setting.single.read<String>('account_id'), account.id);
    expect(await AccountingService.resolveAccountRole(role.key), account.id);
  });
}
