import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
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
    'AUD-T01C-M01-W3-CSH006-FA cash expense rolls back when ledger insertion fails',
    () async {
      final database = await _openM01W3Database();
      addTearDown(() async {
        AccountingService.setMutationListener(null);
        await database.close();
        SqliteMigrationManager.resetForTesting();
      });
      await database.customInsert('''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id)
        VALUES ('m01-w3-expense-drawer', 'M01-W3-EXPENSE', 'M01 W3 expense drawer',
                'cash_drawer', 'acc_cash', 100, ?, ?, 'm01-w3-store', 'main')
      ''', variables: <Variable<Object>>[
        const Variable<String>(_createdAt),
        const Variable<String>(_createdAt),
      ]);
      var mutationNotifications = 0;
      AccountingService.setMutationListener(() => mutationNotifications++);

      await database.customStatement('''
        CREATE TRIGGER m01_w3_reject_cash_expense_ledger
        BEFORE INSERT ON cash_ledger_transactions
        WHEN NEW.reference_type = 'expense'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W3 injected cash expense ledger failure');
        END
      ''');

      final service = CashOperationService(
        database,
        authorization: TestBusinessSessionContext(),
      );
      await expectLater(
        service.expense(
          cashLocationId: 'm01-w3-expense-drawer',
          counterpartAccountId: 'acc_general_expenses',
          amount: 13.40,
          idempotencyKey: 'm01-w3-expense-atomicity',
          storeId: 'm01-w3-store',
          branchId: 'main',
        ),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'M01 W3 injected cash expense ledger failure',
            ),
          ),
        ),
      );

      final location = await database.customSelect(
        "SELECT current_balance FROM cash_locations "
        "WHERE id = 'm01-w3-expense-drawer'",
      ).getSingle();
      final operations = await database.customSelect(
        "SELECT COUNT(*) AS n FROM cash_operations "
        "WHERE idempotency_key = 'm01-w3-expense-atomicity' AND deleted_at = ''",
      ).getSingle();
      final journalEntries = await database.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries "
        "WHERE reference_type = 'expense' AND store_id = 'm01-w3-store'",
      ).getSingle();
      final ledgerRows = await database.customSelect(
        "SELECT COUNT(*) AS n FROM cash_ledger_transactions "
        "WHERE idempotency_key = 'm01-w3-expense-atomicity:ledger'",
      ).getSingle();

      expect(location.read<double>('current_balance'), 100);
      expect(operations.read<int>('n'), 0);
      expect(journalEntries.read<int>('n'), 0);
      expect(ledgerRows.read<int>('n'), 0);
      expect(mutationNotifications, 0);
    },
  );
}
