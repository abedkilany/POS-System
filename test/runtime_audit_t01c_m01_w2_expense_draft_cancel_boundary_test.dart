import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-EXP007-INVALID-BOUNDARY draft expense cancellation is rejected without writes',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const expenseId = 'm01-w2-expense-draft-cancel-boundary';
      const amount = 27.0;
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: expenseId,
          title: 'M01 W2 expense draft cancellation boundary',
          category: 'General',
          amount: amount,
          date: DateTime.utc(2045, 3, 12),
          notes: 'Draft boundary fixture',
        ),
      );
      final db = SqliteMigrationManager.database!;
      final before = await db.customSelect(
        'SELECT expense_status, version, amount FROM expenses WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(before.read<String>('expense_status'), 'Draft');
      expect((before.read<num>('amount')).toDouble(), amount);

      await expectLater(
        store.commerce.cancelExpense(
          expenseId,
          reason: 'Draft expenses must use delete',
        ),
        throwsA(isA<StateError>()),
      );

      final after = await db.customSelect(
        'SELECT expense_status, version, amount, cancel_reason FROM expenses WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(after.read<String>('expense_status'), 'Draft');
      expect(after.read<int>('version'), before.read<int>('version'));
      expect((after.read<num>('amount')).toDouble(), amount);
      expect(after.read<String>('cancel_reason'), '');
      final journalCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'expense' AND reference_id = ?",
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(journalCount.read<int>('count'), 0);
      final cancellationEvents = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'expense' AND entity_id = ? AND operation = 'cancel'",
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(cancellationEvents.read<int>('count'), 0);
    },
  );
}
