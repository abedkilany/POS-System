// AUD-T01C-M01-W3-CSH006-INVALID-BOUNDARY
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

  test('zero and negative cash expenses are rejected without writes',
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
      VALUES ('m01-w3-invalid-expense-drawer', 'M01-W3-INVALID-EXPENSE',
              'M01 W3 invalid expense drawer', 'cash_drawer', 'acc_cash', 100,
              ?, ?, 'm01-w3-store', 'main')
    ''', variables: <Variable<Object>>[
      const Variable<String>(_createdAt),
      const Variable<String>(_createdAt),
    ]);
    final service = CashOperationService(
      database,
      authorization: TestBusinessSessionContext(),
    );
    for (final amount in <double>[0, -13.40]) {
      await expectLater(
        service.expense(
          cashLocationId: 'm01-w3-invalid-expense-drawer',
          counterpartAccountId: 'acc_general_expenses',
          amount: amount,
          idempotencyKey: 'm01-w3-invalid-${amount.toString()}',
          storeId: 'm01-w3-store',
          branchId: 'main',
        ),
        throwsA(isA<ArgumentError>()),
      );
    }

    final operations = await database.customSelect(
      "SELECT COUNT(*) AS count FROM cash_operations "
      "WHERE idempotency_key LIKE 'm01-w3-invalid-%'",
    ).getSingle();
    expect(operations.read<int>('count'), 0);
    final ledger = await database.customSelect(
      "SELECT COUNT(*) AS count FROM cash_ledger_transactions "
      "WHERE idempotency_key LIKE 'm01-w3-invalid-%'",
    ).getSingle();
    expect(ledger.read<int>('count'), 0);
    final journals = await database.customSelect(
      "SELECT COUNT(*) AS count FROM journal_entries "
      "WHERE reference_type = 'expense'",
    ).getSingle();
    expect(journals.read<int>('count'), 0);
    final location = await database.customSelect(
      "SELECT current_balance FROM cash_locations "
      "WHERE id = 'm01-w3-invalid-expense-drawer'",
    ).getSingle();
    expect(location.read<double>('current_balance'), 100.0);
  });
}
