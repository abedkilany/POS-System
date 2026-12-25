import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'bulk expense post records both cash settlements and exact journal values',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final identity = store.runtime.identity;
      final deviceId = store.sync.deviceId;
      const drawerCode = 'M01-W1-EXPENSE-BULK';
      await AccountingService.createCashLocation(
        name: 'M01 W1 bulk expense drawer',
        type: 'cash_drawer',
        code: drawerCode,
        isDefault: true,
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: deviceId,
      );
      final drawer = await db.customSelect(
        'SELECT id, account_id FROM cash_locations '
        "WHERE code = '$drawerCode' AND deleted_at = ''",
      ).getSingle();
      final drawerId = drawer.read<String>('id');
      final cashAccount = drawer.read<String>('account_id');
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: drawerId,
        amount: 100,
        storeId: identity.storeId,
        branchId: identity.branchId,
      );
      await AccountingService.openCashDrawer(
        authorization: store,
        drawerNo: drawerCode,
        openingBalance: 100,
        cashLocationId: drawerId,
        openedBy: 'M01 W1 owner',
        openedByUserId: store.security.activeUser!.id,
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: deviceId,
      );
      final drawerSession = await db.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id = ? "
        "AND status = 'open'",
        variables: <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      final drawerSessionId = drawerSession.read<String>('id');
      final officeExpenseAccount =
          await AccountingService.resolveAccountRole('office_expense');

      final first = Expense(
        id: 'm01-w1-bulk-expense-first',
        title: 'M01 W1 bulk expense first',
        category: 'Office',
        amount: 7.5,
        date: DateTime.utc(2026, 6, 15),
        notes: 'M01 W1 bulk post',
        status: 'Draft',
      );
      final second = Expense(
        id: 'm01-w1-bulk-expense-second',
        title: 'M01 W1 bulk expense second',
        category: 'Office',
        amount: 12.5,
        date: DateTime.utc(2026, 6, 15),
        notes: 'M01 W1 bulk post',
        status: 'Draft',
      );
      await store.commerce.createAndPostExpensesBulk(<Expense>[first, second]);

      for (final expense in <Expense>[first, second]) {
        final inMemory = store.commerce.expenses.singleWhere(
          (item) => item.id == expense.id,
        );
        expect(inMemory.isPosted, isTrue);
        final persisted = await db.customSelect(
          'SELECT expense_status FROM expenses WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(expense.id)],
        ).getSingle();
        expect(persisted.read<String>('expense_status'), 'Posted');
        final journal = await db.customSelect(
          "SELECT id, status FROM journal_entries "
          "WHERE reference_type = 'expense' AND reference_id = ? "
          "AND deleted_at = ''",
          variables: <Variable<Object>>[Variable<String>(expense.id)],
        ).get();
        expect(journal, hasLength(1));
        expect(journal.single.read<String>('status'), 'posted');
        final lines = await db.customSelect(
          'SELECT account_id, debit, credit FROM journal_lines '
          'WHERE entry_id = ? ORDER BY line_no',
          variables: <Variable<Object>>[
            Variable<String>(journal.single.read<String>('id')),
          ],
        ).get();
        expect(lines, hasLength(2));
        expect(lines.first.read<String>('account_id'), officeExpenseAccount);
        expect(lines.first.read<double>('debit'), expense.amount);
        expect(lines.first.read<double>('credit'), 0);
        expect(lines.last.read<String>('account_id'), cashAccount);
        expect(lines.last.read<double>('debit'), 0);
        expect(lines.last.read<double>('credit'), expense.amount);
        final operation = await db.customSelect(
          'SELECT amount, cash_location_id, cash_drawer_session_id '
          'FROM cash_operations WHERE idempotency_key = ?',
          variables: <Variable<Object>>[
            Variable<String>('expense:${expense.id}'),
          ],
        ).getSingle();
        expect(operation.read<double>('amount'), expense.amount);
        expect(operation.read<String>('cash_location_id'), drawerId);
        expect(operation.read<String>('cash_drawer_session_id'), drawerSessionId);
      }
      final finalBalance = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect(finalBalance.read<double>('current_balance'), 80);

      final invalidBatch = <Expense>[
        Expense(
          id: 'm01-w1-bulk-expense-invalid-valid-peer',
          title: 'M01 W1 valid peer in invalid batch',
          category: 'Office',
          amount: 5,
          date: DateTime.utc(2026, 6, 15),
          notes: 'M01 W1 invalid bulk boundary',
          status: 'Draft',
        ),
        Expense(
          id: 'm01-w1-bulk-expense-zero',
          title: 'M01 W1 zero bulk expense',
          category: 'Office',
          amount: 0,
          date: DateTime.utc(2026, 6, 15),
          notes: 'M01 W1 invalid bulk boundary',
          status: 'Draft',
        ),
      ];
      await expectLater(
        store.commerce.createAndPostExpensesBulk(invalidBatch),
        throwsArgumentError,
      );
      for (final expense in invalidBatch) {
        expect(
          store.commerce.expenses.any((item) => item.id == expense.id),
          isFalse,
        );
        final persisted = await db.customSelect(
          'SELECT COUNT(*) AS row_count FROM expenses WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(expense.id)],
        ).getSingle();
        expect(persisted.read<int>('row_count'), 0);
      }
      final balanceAfterRejectedBatch = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect(balanceAfterRejectedBatch.read<double>('current_balance'), 80);

      final failedBatch = <Expense>[
        Expense(
          id: 'm01-w1-bulk-expense-failure-first',
          title: 'M01 W1 first failed bulk expense',
          category: 'Office',
          amount: 6,
          date: DateTime.utc(2026, 6, 15),
          notes: 'M01 W1 failure atomicity',
          status: 'Draft',
        ),
        Expense(
          id: 'm01-w1-bulk-expense-failure-second',
          title: 'M01 W1 second failed bulk expense',
          category: 'Office',
          amount: 8,
          date: DateTime.utc(2026, 6, 15),
          notes: 'M01 W1 failure atomicity',
          status: 'Draft',
        ),
      ];
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w1_fail_second_bulk_expense
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_id = 'm01-w1-bulk-expense-failure-second'
        BEGIN SELECT RAISE(ABORT, 'injected second bulk expense failure'); END
      ''');
      try {
        await expectLater(
          store.commerce.createAndPostExpensesBulk(failedBatch),
          throwsA(anything),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_fail_second_bulk_expense',
        );
      }
      for (final expense in failedBatch) {
        expect(
          store.commerce.expenses.any((item) => item.id == expense.id),
          isFalse,
        );
        final persisted = await db.customSelect(
          'SELECT COUNT(*) AS row_count FROM expenses WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(expense.id)],
        ).getSingle();
        expect(persisted.read<int>('row_count'), 0);
        final journalCount = await db.customSelect(
          "SELECT COUNT(*) AS row_count FROM journal_entries "
          "WHERE reference_type = 'expense' AND reference_id = ?",
          variables: <Variable<Object>>[Variable<String>(expense.id)],
        ).getSingle();
        expect(journalCount.read<int>('row_count'), 0);
        final operationCount = await db.customSelect(
          'SELECT COUNT(*) AS row_count FROM cash_operations '
          'WHERE idempotency_key = ?',
          variables: <Variable<Object>>[
            Variable<String>('expense:${expense.id}'),
          ],
        ).getSingle();
        expect(operationCount.read<int>('row_count'), 0);
      }
      final balanceAfterFailedBatch = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect(balanceAfterFailedBatch.read<double>('current_balance'), 80);

      await store.commerce.cancelExpense(
        first.id,
        reason: 'M01 W1 bulk post reversal witness',
      );
      final cancelled = store.commerce.expenses.singleWhere(
        (item) => item.id == first.id,
      );
      expect(cancelled.isCancelled, isTrue);
      final persistedCancelled = await db.customSelect(
        'SELECT expense_status FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(first.id)],
      ).getSingle();
      expect(persistedCancelled.read<String>('expense_status'), 'Cancelled');
      final originalJournal = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'expense' "
        "AND reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(first.id)],
      ).getSingle();
      final journalHistory = await db.customSelect(
        'SELECT id, reversed_entry_id, status FROM journal_entries '
        'WHERE id = ? OR reversed_entry_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(originalJournal.read<String>('id')),
          Variable<String>(originalJournal.read<String>('id')),
        ],
      ).get();
      expect(journalHistory, hasLength(2));
      expect(
        journalHistory.any(
          (row) =>
              row.read<String>('reversed_entry_id') ==
              originalJournal.read<String>('id'),
        ),
        isTrue,
      );
      final reversalJournal = journalHistory.singleWhere(
        (row) =>
            row.read<String>('reversed_entry_id') ==
            originalJournal.read<String>('id'),
      );
      expect(reversalJournal.read<String>('status'), 'posted');
      final reversalLines = await db.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines '
        'WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[
          Variable<String>(reversalJournal.read<String>('id')),
        ],
      ).get();
      expect(reversalLines, hasLength(2));
      expect(
        reversalLines.first.read<String>('account_id'),
        officeExpenseAccount,
      );
      expect(reversalLines.first.read<double>('debit'), 0);
      expect(reversalLines.first.read<double>('credit'), 7.5);
      expect(reversalLines.last.read<String>('account_id'), cashAccount);
      expect(reversalLines.last.read<double>('debit'), 7.5);
      expect(reversalLines.last.read<double>('credit'), 0);
      final survivingBulkMember = store.commerce.expenses.singleWhere(
        (item) => item.id == second.id,
      );
      expect(survivingBulkMember.isPosted, isTrue);
      final persistedSurvivor = await db.customSelect(
        'SELECT expense_status FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(second.id)],
      ).getSingle();
      expect(persistedSurvivor.read<String>('expense_status'), 'Posted');
      final reversedOperation = await db.customSelect(
        'SELECT status FROM cash_operations WHERE idempotency_key = ?',
        variables: <Variable<Object>>[
          Variable<String>('expense:${first.id}'),
        ],
      ).getSingle();
      expect(reversedOperation.read<String>('status'), 'reversed');
      final balanceAfterCancel = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect(balanceAfterCancel.read<double>('current_balance'), 87.5);
    },
  );
}
