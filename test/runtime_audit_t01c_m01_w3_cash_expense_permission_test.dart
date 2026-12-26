// AUD-T01C-M01-W3-CSH006-PERMISSIONS
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'support/test_business_session_context.dart';

const _createdAt = '2026-08-19T12:00:00.000Z';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cash expense without cash-box permission writes no financial rows',
      () async {
    final database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
    addTearDown(() async {
      await database.close();
      SqliteMigrationManager.resetForTesting();
    });
    await database.customInsert('''
      INSERT INTO cash_locations
        (id, code, name, type, account_id, current_balance, created_at,
         updated_at, store_id, branch_id)
      VALUES ('m01-w3-denied-expense-drawer', 'M01-W3-DENIED-EXPENSE',
              'M01 W3 denied expense drawer', 'cash_drawer', 'acc_cash', 100,
              ?, ?, 'm01-w3-store', 'main')
    ''', variables: <Variable<Object>>[
      const Variable<String>(_createdAt),
      const Variable<String>(_createdAt),
    ]);

    await expectLater(
      CashOperationService(
        database,
        authorization: TestBusinessSessionContext(permissions: <String>{}),
      ).expense(
        cashLocationId: 'm01-w3-denied-expense-drawer',
        counterpartAccountId: 'acc_general_expenses',
        amount: 13.40,
        idempotencyKey: 'm01-w3-denied-expense',
        storeId: 'm01-w3-store',
        branchId: 'main',
      ),
      throwsA(isA<StateError>()),
    );

    final operationCount = await database.customSelect(
      "SELECT COUNT(*) AS count FROM cash_operations "
      "WHERE idempotency_key = 'm01-w3-denied-expense'",
    ).getSingle();
    expect(operationCount.read<int>('count'), 0);
    final ledgerCount = await database.customSelect(
      "SELECT COUNT(*) AS count FROM cash_ledger_transactions "
      "WHERE idempotency_key = 'm01-w3-denied-expense:ledger'",
    ).getSingle();
    expect(ledgerCount.read<int>('count'), 0);
    final journalCount = await database.customSelect(
      "SELECT COUNT(*) AS count FROM journal_entries "
      "WHERE reference_id = 'm01-w3-denied-expense'",
    ).getSingle();
    expect(journalCount.read<int>('count'), 0);
    final location = await database.customSelect(
      "SELECT current_balance FROM cash_locations "
      "WHERE id = 'm01-w3-denied-expense-drawer'",
    ).getSingle();
    expect(location.read<double>('current_balance'), 100.0);
  });
}
