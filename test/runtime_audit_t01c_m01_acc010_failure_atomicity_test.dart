import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    AccountingService.setMutationListener(null);
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(() async {
    AccountingService.setMutationListener(null);
    await SqliteMigrationManager.resetForTesting();
    await database.close();
  });

  test(
    'AUD-T01C-M01-ACC010-FAILURE_ATOMICITY failed default payment-account insert rolls back prior default reset',
    () async {
      await AccountingService.createPaymentAccount(
        name: 'T01C existing default card',
        type: 'card',
        accountId: 'acc_cash',
        isDefault: true,
      );
      final priorDefault = await database.customSelect(
        "SELECT id FROM payment_accounts "
        "WHERE name = 'T01C existing default card' AND is_default = 1",
      ).getSingle();
      var mutationCallbacks = 0;
      AccountingService.setMutationListener(() => mutationCallbacks++);

      await database.customStatement('''
        CREATE TRIGGER t01c_reject_payment_account_insert
        BEFORE INSERT ON payment_accounts
        WHEN NEW.name = 'T01C rejected default card'
        BEGIN
          SELECT RAISE(ABORT, 'T01C injected payment-account insert failure');
        END;
      ''');

      await expectLater(
        AccountingService.createPaymentAccount(
          name: 'T01C rejected default card',
          type: 'card',
          accountId: 'acc_cash',
          isDefault: true,
        ),
        throwsA(isA<Exception>()),
      );

      final defaultsAfter = await database.customSelect(
        "SELECT id FROM payment_accounts "
        "WHERE type = 'card' AND is_default = 1 AND deleted_at = ''",
      ).get();
      final rejectedRows = await database.customSelect(
        "SELECT COUNT(*) AS n FROM payment_accounts "
        "WHERE name = 'T01C rejected default card'",
      ).getSingle();
      final auditRows = await database.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_audit_log "
        "WHERE action = 'create_payment_account' "
        "AND details = 'T01C rejected default card'",
      ).getSingle();

      expect(
        defaultsAfter.map((row) => row.data['id'].toString()).toList(),
        <String>[priorDefault.data['id'].toString()],
      );
      expect((rejectedRows.data['n'] as num).toInt(), 0);
      expect((auditRows.data['n'] as num).toInt(), 0);
      expect(mutationCallbacks, 0);
    },
  );
}
