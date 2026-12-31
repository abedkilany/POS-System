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
    'AUD-T01C-M01-ACC008-FAILURE_ATOMICITY failed default-location insert rolls back prior default reset',
    () async {
      await AccountingService.createCashLocation(
        name: 'T01C existing default drawer',
        type: 'cash_drawer',
        code: 'T01C-ACC008-EXISTING',
        accountId: 'acc_cash',
        isDefault: true,
      );
      final priorDefault = await database.customSelect(
        "SELECT id FROM cash_locations "
        "WHERE code = 'T01C-ACC008-EXISTING' AND is_default = 1",
      ).getSingle();
      final auditBefore = await database.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_audit_log "
        "WHERE action = 'create_cash_location' "
        "AND details = 'T01C rejected default drawer'",
      ).getSingle();
      expect((auditBefore.data['n'] as num).toInt(), 0);
      var mutationCallbacks = 0;
      AccountingService.setMutationListener(() => mutationCallbacks++);

      await database.customStatement('''
        CREATE TRIGGER t01c_reject_default_location_insert
        BEFORE INSERT ON cash_locations
        WHEN NEW.code = 'T01C-ACC008-REJECTED'
        BEGIN
          SELECT RAISE(ABORT, 'T01C injected cash-location insert failure');
        END;
      ''');

      await expectLater(
        AccountingService.createCashLocation(
          name: 'T01C rejected default drawer',
          type: 'cash_drawer',
          code: 'T01C-ACC008-REJECTED',
          accountId: 'acc_cash',
          isDefault: true,
        ),
        throwsA(isA<Exception>()),
      );

      final priorAfter = await database.customSelect(
        'SELECT is_default FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(priorDefault.data['id'].toString()),
        ],
      ).getSingle();
      final rejectedRows = await database.customSelect(
        "SELECT COUNT(*) AS n FROM cash_locations "
        "WHERE code = 'T01C-ACC008-REJECTED'",
      ).getSingle();
      final defaultsAfter = await database.customSelect(
        "SELECT id FROM cash_locations WHERE type = 'cash_drawer' "
        "AND is_default = 1 AND deleted_at = ''",
      ).get();
      final auditAfter = await database.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_audit_log "
        "WHERE action = 'create_cash_location' "
        "AND details = 'T01C rejected default drawer'",
      ).getSingle();

      expect((priorAfter.data['is_default'] as num).toInt(), 1);
      expect(
        defaultsAfter.map((row) => row.data['id'].toString()).toList(),
        <String>[priorDefault.data['id'].toString()],
      );
      expect((rejectedRows.data['n'] as num).toInt(), 0);
      expect((auditAfter.data['n'] as num).toInt(), 0);
      expect(mutationCallbacks, 0);
    },
  );
}
