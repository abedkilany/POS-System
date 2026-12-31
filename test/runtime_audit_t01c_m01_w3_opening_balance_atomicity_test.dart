import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openM01W3Database() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-M01-W3-ACC009-FA opening balance transaction rolls back when cash balance write fails',
    () async {
      final database = await _openM01W3Database();
      addTearDown(() async {
        AccountingService.setMutationListener(null);
        await database.close();
        SqliteMigrationManager.resetForTesting();
      });
      await AccountingService.createCashLocation(
        name: 'M01 W3 atomicity drawer',
        type: 'cash_drawer',
        code: 'M01-W3-OPENING-ATOMICITY',
        accountId: 'acc_cash',
      );
      final location = await database.customSelect(
        "SELECT id, current_balance FROM cash_locations "
        "WHERE code = 'M01-W3-OPENING-ATOMICITY' AND deleted_at = ''",
      ).getSingle();
      final locationId = location.read<String>('id');
      expect(location.read<double>('current_balance'), 0);
      var mutationNotifications = 0;
      AccountingService.setMutationListener(() => mutationNotifications++);

      await database.customStatement('''
        CREATE TRIGGER m01_w3_reject_opening_balance_update
        BEFORE UPDATE OF current_balance ON cash_locations
        WHEN OLD.id = '$locationId'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W3 injected opening balance write failure');
        END
      ''');

      await expectLater(
        AccountingService.recordOpeningCashLocationBalance(
          cashLocationId: locationId,
          amount: 23.45,
          storeId: 'm01-w3-store',
          branchId: 'main',
          notes: 'atomicity fault fixture',
        ),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'M01 W3 injected opening balance write failure',
            ),
          ),
        ),
      );

      final persistedLocation = await database.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(locationId)],
      ).getSingle();
      final openingEntries = await database.customSelect(
        '''
          SELECT COUNT(*) AS n FROM journal_entries
          WHERE reference_type = 'opening_balance'
            AND reference_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('opening-balance-$locationId'),
        ],
      ).getSingle();
      final openingLines = await database.customSelect(
        '''
          SELECT COUNT(*) AS n FROM journal_lines jl
          INNER JOIN journal_entries je ON je.id = jl.entry_id
          WHERE je.reference_type = 'opening_balance'
            AND je.reference_id = ? AND je.deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('opening-balance-$locationId'),
        ],
      ).getSingle();

      expect(persistedLocation.read<double>('current_balance'), 0);
      expect(openingEntries.read<int>('n'), 0);
      expect(openingLines.read<int>('n'), 0);
      expect(mutationNotifications, 0);
    },
  );
}
