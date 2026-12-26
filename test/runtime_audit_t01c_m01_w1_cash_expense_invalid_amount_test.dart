import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'support/test_business_session_context.dart';

void main() {
  test(
    'AUD-T01C-M01-W1-CSH006-BOUNDARY sub-cent cash expense rejects before durable writes',
    () async {
      final database = VentioDriftDatabase(NativeDatabase.memory());
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);
      var mutationNotifications = 0;
      AccountingService.setMutationListener(() => mutationNotifications++);
      addTearDown(() async {
        AccountingService.setMutationListener(null);
        await database.close();
        SqliteMigrationManager.resetForTesting();
      });

      const locationId = 'm01-w1-csh006-expense-drawer';
      const idempotencyKey = 'm01-w1-csh006-sub-cent';
      const createdAt = '2026-12-25T12:00:00.000Z';
      await database.customInsert('''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 100, ?, ?, ?, ?)
        ''', variables: const <Variable<Object>>[
        Variable<String>(locationId),
        Variable<String>('M01-W1-CSH006-BOUNDARY'),
        Variable<String>('M01 W1 CSH006 boundary drawer'),
        Variable<String>(createdAt),
        Variable<String>(createdAt),
        Variable<String>('m01-w1-store'),
        Variable<String>('main'),
      ]);

      final service = CashOperationService(
        database,
        authorization: TestBusinessSessionContext(),
      );
      await expectLater(
        service.expense(
          cashLocationId: locationId,
          counterpartAccountId: 'acc_general_expenses',
          amount: 0.004,
          idempotencyKey: idempotencyKey,
          storeId: 'm01-w1-store',
          branchId: 'main',
        ),
        throwsArgumentError,
      );

      final location = await database.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(locationId)],
      ).getSingle();
      final operation = await database.customSelect(
        'SELECT COUNT(*) AS n FROM cash_operations WHERE idempotency_key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(idempotencyKey),
        ],
      ).getSingle();
      final journals = await database.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'expense'",
      ).getSingle();
      final ledger = await database.customSelect(
        'SELECT COUNT(*) AS n FROM cash_ledger_transactions '
        'WHERE idempotency_key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('$idempotencyKey:ledger'),
        ],
      ).getSingle();

      expect(location.read<double>('current_balance'), 100);
      expect(operation.read<int>('n'), 0);
      expect(journals.read<int>('n'), 0);
      expect(ledger.read<int>('n'), 0);
      expect(mutationNotifications, 0);
    },
  );
}
