import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-EXP007-RETRY replaying posted expense cancellation leaves one durable reversal',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const expenseId = 'm01-w2-expense-cancel-replay';
      final date = DateTime.utc(2043, 2, 18, 9);
      await store.commerce.createAndPostExpensesBulk(<Expense>[
        Expense(
          id: expenseId,
          title: 'M01 W2 cancel replay expense',
          category: 'General',
          amount: 27,
          date: date,
          notes: 'M01 W2 cancellation replay fixture',
          status: 'Draft',
        ),
      ]);

      final postedBefore = await SqliteMigrationManager.database!
          .customSelect(
            "SELECT COUNT(*) AS count FROM journal_entries "
            "WHERE reference_type = 'expense' AND reference_id = ? "
            "AND status = 'posted' AND deleted_at = ''",
            variables: <Variable<Object>>[Variable<String>(expenseId)],
          )
          .getSingle();
      expect(postedBefore.read<int>('count'), 1);

      await store.commerce.cancelExpense(expenseId, reason: 'M01 W2 replay');
      await store.commerce.cancelExpense(expenseId, reason: 'M01 W2 replay');

      final state = await SqliteMigrationManager.database!.customSelect(
        'SELECT expense_status, cancel_reason FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      final reversalCount = await SqliteMigrationManager.database!
          .customSelect(
            "SELECT COUNT(*) AS count FROM journal_entries rev "
            "INNER JOIN journal_entries original "
            'ON original.id = rev.reversed_entry_id '
            "WHERE original.reference_type = 'expense' "
            'AND original.reference_id = ? AND rev.deleted_at = \'\' '
            "AND rev.status = 'posted'",
            variables: <Variable<Object>>[Variable<String>(expenseId)],
          )
          .getSingle();

      expect(state.read<String>('expense_status'), 'Cancelled');
      expect(state.read<String>('cancel_reason'), 'M01 W2 replay');
      expect(reversalCount.read<int>('count'), 1);
      final syncState = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'sync_changes_v1' "
        "UNION ALL SELECT value FROM local_key_values "
        "WHERE key = 'sync_changes_v1' LIMIT 1",
      ).getSingle();
      final syncChanges = jsonDecode(syncState.read<String>('value'))
          as List<dynamic>;
      final cancellationChanges = syncChanges
          .map((item) => Map<String, dynamic>.from(item as Map))
          .where((item) =>
              item['entityType'] == 'expense' &&
              item['entityId'] == expenseId &&
              item['operation'] == 'cancel')
          .toList(growable: false);
      expect(cancellationChanges, hasLength(1));
      final cancelPayload = Map<String, dynamic>.from(
        cancellationChanges.single['payload'] as Map,
      );
      expect(cancelPayload['status'], 'Cancelled');
      expect(cancelPayload['cancelReason'], 'M01 W2 replay');
      expect(store.commerce.expenses.single.isCancelled, isTrue);
    },
  );
}
