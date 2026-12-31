import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'support/test_business_session_context.dart';

const _createdAt = '2026-08-19T12:00:00.000Z';

Future<VentioDriftDatabase> _openM01W3Database() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-M01-W3-CSH005-FA cash transfer rolls back when ledger insertion fails',
    () async {
      final database = await _openM01W3Database();
      addTearDown(() async {
        AccountingService.setMutationListener(null);
        await database.close();
        SqliteMigrationManager.resetForTesting();
      });
      for (final location in <List<Object>>[
        <Object>['m01-w3-transfer-from', 'M01-W3-FROM', 100.0],
        <Object>['m01-w3-transfer-to', 'M01-W3-TO', 30.0],
      ]) {
        await database.customInsert('''
          INSERT INTO cash_locations
            (id, code, name, type, account_id, current_balance, created_at,
             updated_at, store_id, branch_id)
          VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', ?, ?, ?, 'm01-w3-store', 'main')
        ''', variables: <Variable<Object>>[
          Variable<String>(location[0] as String),
          Variable<String>(location[1] as String),
          Variable<String>('M01 W3 ${location[1]}'),
          Variable<double>(location[2] as double),
          const Variable<String>(_createdAt),
          const Variable<String>(_createdAt),
        ]);
      }
      var mutationNotifications = 0;
      AccountingService.setMutationListener(() => mutationNotifications++);

      await database.customStatement('''
        CREATE TRIGGER m01_w3_reject_cash_transfer_ledger
        BEFORE INSERT ON cash_ledger_transactions
        WHEN NEW.reference_type = 'cash_transfer'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W3 injected cash transfer ledger failure');
        END
      ''');

      await expectLater(
        AccountingService.createCashTransfer(
          authorization: TestBusinessSessionContext(),
          fromLocationId: 'm01-w3-transfer-from',
          toLocationId: 'm01-w3-transfer-to',
          amount: 20,
          idempotencyKey: 'm01-w3-transfer-atomicity',
          storeId: 'm01-w3-store',
          branchId: 'main',
        ),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'M01 W3 injected cash transfer ledger failure',
            ),
          ),
        ),
      );

      final locations = await database.customSelect('''
        SELECT id, current_balance FROM cash_locations
        WHERE id IN ('m01-w3-transfer-from', 'm01-w3-transfer-to')
        ORDER BY id
      ''').get();
      final transfers = await database.customSelect(
        "SELECT COUNT(*) AS n FROM cash_transfers "
        "WHERE idempotency_key = 'm01-w3-transfer-atomicity' AND deleted_at = ''",
      ).getSingle();
      final journalEntries = await database.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries "
        "WHERE reference_type = 'cash_transfer' AND store_id = 'm01-w3-store'",
      ).getSingle();
      final ledgerRows = await database.customSelect(
        "SELECT COUNT(*) AS n FROM cash_ledger_transactions "
        "WHERE idempotency_key IN "
        "('m01-w3-transfer-atomicity:out', 'm01-w3-transfer-atomicity:in')",
      ).getSingle();

      expect(locations, hasLength(2));
      expect(locations[0].read<String>('id'), 'm01-w3-transfer-from');
      expect(locations[0].read<double>('current_balance'), 100);
      expect(locations[1].read<String>('id'), 'm01-w3-transfer-to');
      expect(locations[1].read<double>('current_balance'), 30);
      expect(transfers.read<int>('n'), 0);
      expect(journalEntries.read<int>('n'), 0);
      expect(ledgerRows.read<int>('n'), 0);
      expect(mutationNotifications, 0);
    },
  );
}
