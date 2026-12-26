import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'EXP-003.reversal restoring a deleted draft preserves identity and history',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final createdAt = DateTime.utc(2026, 12, 26, 9, 15);
      const expenseId = 'm01-w1-expense-draft-reversal';
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: expenseId,
          title: 'M01 W1 Recoverable Draft',
          category: 'Office',
          amount: 18.75,
          date: createdAt,
          notes: 'Original draft contents',
          status: 'Draft',
          createdAt: createdAt,
          updatedAt: createdAt,
        ),
      );

      await store.commerce.deleteDraftExpense(expenseId);
      final deletedExpense = store.commerce.expenses.singleWhere(
        (item) => item.id == expenseId,
      );
      expect(deletedExpense.isDeleted, isTrue);
      expect(deletedExpense.amount, 18.75);

      await store.commerce.addOrUpdateExpense(
        deletedExpense.copyWith(clearDeletedAt: true),
      );

      final database = SqliteMigrationManager.database!;
      final persisted = await database.customSelect(
        'SELECT id, title, category, amount, expense_status, deleted_at '
        'FROM expenses WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      final changeSetting = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('sync_changes_v1'),
        ],
      ).getSingle();
      final expenseChanges =
          (jsonDecode(changeSetting.read<String>('value')) as List<dynamic>)
              .whereType<Map>()
              .where((change) =>
                  change['entityType'] == 'expense' &&
                  change['entityId'] == expenseId)
              .toList(growable: false);
      final restored = store.commerce.expenses.singleWhere(
        (item) => item.id == expenseId,
      );

      expect(persisted.read<String>('id'), expenseId);
      expect(persisted.read<String>('title'), 'M01 W1 Recoverable Draft');
      expect(persisted.read<String>('category'), 'Office');
      expect(persisted.read<double>('amount'), 18.75);
      expect(persisted.read<String>('expense_status'), 'Draft');
      expect(persisted.read<String>('deleted_at'), isEmpty);
      expect(restored.isDeleted, isFalse);
      expect(restored.amount, 18.75);
      expect(
        expenseChanges.map((change) => change['operation']),
        containsAll(<String>['create', 'delete', 'update']),
      );
      expect(
        expenseChanges.where((change) => change['operation'] == 'delete'),
        hasLength(1),
      );
      expect(
        expenseChanges.where((change) => change['operation'] == 'update'),
        hasLength(1),
      );
    },
  );
}
