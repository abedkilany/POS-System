import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W1-EXP005-BOUNDARY invalid later batch item prevents every expense write',
    () async {
      final database = SqliteMigrationManager.database!;
      var mutationNotifications = 0;
      AccountingService.setMutationListener(() => mutationNotifications++);
      addTearDown(() => AccountingService.setMutationListener(null));

      const validId = 'm01-w1-exp005-valid-before-invalid';
      const invalidId = 'm01-w1-exp005-invalid-after-valid';
      await expectLater(
        store.commerce.createAndPostExpensesBulk(<Expense>[
          Expense(
            id: validId,
            title: 'Valid prefix expense',
            category: 'General',
            amount: 12.34,
            date: DateTime.utc(2026, 12, 25),
            notes: 'Valid item precedes the invalid boundary.',
          ),
          Expense(
            id: invalidId,
            title: 'Invalid batch expense',
            category: 'General',
            amount: -0.01,
            date: DateTime.utc(2026, 12, 25),
            notes: 'Negative amount boundary.',
          ),
        ]),
        throwsArgumentError,
      );

      expect(store.commerce.expenses, isEmpty);
      final expenseRows = await database.customSelect(
        'SELECT id FROM expenses WHERE id IN (?, ?) AND deleted_at = \'\'',
        variables: const <Variable<Object>>[
          Variable<String>(validId),
          Variable<String>(invalidId),
        ],
      ).get();
      final journalRows = await database.customSelect(
        '''
        SELECT id FROM journal_entries
        WHERE reference_type = 'expense' AND reference_id IN (?, ?)
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(validId),
          Variable<String>(invalidId),
        ],
      ).get();
      final cashOperations = await database.customSelect(
        'SELECT id FROM cash_operations WHERE idempotency_key IN (?, ?)',
        variables: const <Variable<Object>>[
          Variable<String>('expense:$validId'),
          Variable<String>('expense:$invalidId'),
        ],
      ).get();
      final compatibilityMovements = await database.customSelect(
        'SELECT id FROM account_transactions WHERE reference_id IN (?, ?)',
        variables: const <Variable<Object>>[
          Variable<String>(validId),
          Variable<String>(invalidId),
        ],
      ).get();
      final ledgerRows = await database.customSelect(
        '''
        SELECT id FROM cash_ledger_transactions
        WHERE reference_type = 'expense' AND reference_id IN (?, ?)
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(validId),
          Variable<String>(invalidId),
        ],
      ).get();
      final recordedChanges = store.sync.changes.where(
        (change) =>
            change.entityType == 'expense' &&
            (change.entityId == validId || change.entityId == invalidId),
      );

      expect(expenseRows, isEmpty);
      expect(journalRows, isEmpty);
      expect(cashOperations, isEmpty);
      expect(compatibilityMovements, isEmpty);
      expect(ledgerRows, isEmpty);
      expect(recordedChanges, isEmpty);
      expect(mutationNotifications, 0);
    },
  );
}
