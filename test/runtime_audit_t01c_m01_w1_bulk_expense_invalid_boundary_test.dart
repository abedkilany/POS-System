import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'bulk expense posting rejects each invalid boundary before any durable effect',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final invalidExpenses = <Expense>[
        Expense(
          id: 'm01-w1-bulk-invalid-title',
          title: '   ',
          category: 'General',
          amount: 10,
          date: DateTime.utc(2026, 12, 1),
          notes: 'blank title boundary',
        ),
        Expense(
          id: 'm01-w1-bulk-invalid-category',
          title: 'Valid title',
          category: '   ',
          amount: 10,
          date: DateTime.utc(2026, 12, 1),
          notes: 'blank category boundary',
        ),
        Expense(
          id: 'm01-w1-bulk-invalid-nan',
          title: 'Nonfinite amount',
          category: 'General',
          amount: double.nan,
          date: DateTime.utc(2026, 12, 1),
          notes: 'nonfinite amount boundary',
        ),
        Expense(
          id: 'm01-w1-bulk-invalid-zero',
          title: 'Zero amount',
          category: 'General',
          amount: 0,
          date: DateTime.utc(2026, 12, 1),
          notes: 'zero amount boundary',
        ),
        Expense(
          id: 'm01-w1-bulk-invalid-negative',
          title: 'Negative amount',
          category: 'General',
          amount: -0.01,
          date: DateTime.utc(2026, 12, 1),
          notes: 'negative amount boundary',
        ),
      ];

      for (final expense in invalidExpenses) {
        await expectLater(
          store.commerce.createAndPostExpensesBulk(<Expense>[expense]),
          throwsA(isA<ArgumentError>()),
        );
        expect(store.commerce.expenses.any((item) => item.id == expense.id),
            isFalse);
        final db = SqliteMigrationManager.database!;
        final persisted = await db.customSelect(
          'SELECT COUNT(*) AS row_count FROM expenses WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(expense.id)],
        ).getSingle();
        final journal = await db.customSelect(
          "SELECT COUNT(*) AS row_count FROM journal_entries "
          "WHERE reference_type = 'expense' AND reference_id = ?",
          variables: <Variable<Object>>[Variable<String>(expense.id)],
        ).getSingle();
        final sync = store.sync.changes.where(
          (change) => change.entityType == 'expense' &&
              change.entityId == expense.id,
        );
        expect(persisted.read<int>('row_count'), 0);
        expect(journal.read<int>('row_count'), 0);
        expect(sync, isEmpty);
      }
    },
  );
}
