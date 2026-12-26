import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Expense _draft(AppStore store, String id) {
  final now = DateTime.utc(2026, 9, 5, 9);
  return Expense(
    id: id,
    title: 'M01 W3 atomic draft',
    category: 'Occupancy',
    amount: 80,
    date: now,
    notes: 'Disposable failure-atomicity fixture',
    status: 'Draft',
    createdAt: now,
    updatedAt: now,
    deviceId: store.runtime.identity.deviceId,
    storeId: store.runtime.identity.storeId,
    branchId: store.runtime.identity.branchId,
    lastModifiedByDeviceId: store.runtime.identity.deviceId,
  );
}

Future<int> _rowCount(String table, String where) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
  ).getSingle();
  return row.read<int>('n');
}

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(() async {
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  test(
    'failed draft insert leaves no durable row, in-memory draft, or sync event',
    () async {
      const expenseId = 'm01-w3-expense-atomicity-failure';
      final beforeEvents = store.sync.changes
          .where((change) =>
              change.entityType == 'expense' && change.entityId == expenseId)
          .length;
      await SqliteMigrationManager.database!.customStatement('''
        CREATE TRIGGER m01_w3_abort_expense_draft
        BEFORE INSERT ON expenses
        WHEN NEW.id = '$expenseId'
        BEGIN SELECT RAISE(ABORT, 'M01 W3 injected expense insert failure'); END;
      ''');

      await expectLater(
        store.commerce.addOrUpdateExpense(_draft(store, expenseId)),
        throwsA(anything),
      );

      expect(await _rowCount('expenses', "id = '$expenseId'"), 0);
      expect(
        store.commerce.expenses.where((expense) => expense.id == expenseId),
        isEmpty,
      );
      expect(
        store.sync.changes
            .where((change) =>
                change.entityType == 'expense' && change.entityId == expenseId)
            .length,
        beforeEvents,
      );
    },
  );
}
