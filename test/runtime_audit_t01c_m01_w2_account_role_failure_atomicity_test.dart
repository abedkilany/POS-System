import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openM01W2RoleDatabase() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    AccountingService.setMutationListener(null);
    database = await _openM01W2RoleDatabase();
  });

  tearDown(() async {
    AccountingService.setMutationListener(null);
    await SqliteMigrationManager.resetForTesting();
    await database.close();
  });

  // AUD-T01C-M01-W2-ACC005-FAILURE_ATOMICITY
  test(
    'failed legacy role-setting write rolls back both role values and emits no mutation',
    () async {
      final original = await AccountingService.createAccount(
        code: 'M01-W2-ROLE-ORIGINAL',
        name: 'M01 W2 original role account',
        type: 'revenue',
        normalBalance: 'credit',
      );
      final requested = await AccountingService.createAccount(
        code: 'M01-W2-ROLE-REQUESTED',
        name: 'M01 W2 requested role account',
        type: 'revenue',
        normalBalance: 'credit',
      );
      await AccountingService.updateAccountRole(
        roleKey: 'sales_revenue',
        accountId: original.id,
      );

      // Prime the service caches before injecting the second-write failure.
      expect(
        await AccountingService.resolveAccountRole('sales_revenue'),
        original.id,
      );
      expect(
        (await AccountingService.readDefaultAccountMap())['default_sales_account_id'],
        original.id,
      );
      final auditBefore = await database.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_audit_log "
        "WHERE action = 'update_account_role' AND entity_id = 'role_sales_revenue_account_id'",
      ).getSingle();
      var mutations = 0;
      AccountingService.setMutationListener(() => mutations++);

      // The role row is written first; rejecting its paired legacy key makes
      // this fail inside the service transaction after the first write.
      await database.customStatement('''
        CREATE TRIGGER reject_m01_w2_legacy_sales_role_update
        BEFORE UPDATE ON accounting_settings
        WHEN OLD.key = 'default_sales_account_id'
          AND NEW.account_id <> OLD.account_id
        BEGIN
          SELECT RAISE(ABORT, 'injected M01 W2 legacy setting failure');
        END
      ''');

      await expectLater(
        AccountingService.updateAccountRole(
          roleKey: 'sales_revenue',
          accountId: requested.id,
        ),
        throwsA(isA<Exception>()),
      );

      final persistedPair = await database.customSelect(
        "SELECT key, account_id FROM accounting_settings "
        "WHERE key IN ('role_sales_revenue_account_id', 'default_sales_account_id') "
        'ORDER BY key',
      ).get();
      expect(persistedPair, hasLength(2));
      expect(
        persistedPair.map((row) => row.read<String>('account_id')).toSet(),
        <String>{original.id},
      );
      expect(await AccountingService.resolveAccountRole('sales_revenue'), original.id);
      expect(
        (await AccountingService.readDefaultAccountMap())['default_sales_account_id'],
        original.id,
      );
      expect(mutations, 0);

      final auditAfter = await database.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_audit_log "
        "WHERE action = 'update_account_role' AND entity_id = 'role_sales_revenue_account_id'",
      ).getSingle();
      expect(auditAfter.read<int>('n'), auditBefore.read<int>('n'));
    },
  );
}
