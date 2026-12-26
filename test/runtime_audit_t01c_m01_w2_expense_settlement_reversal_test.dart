import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-EXP008-REVERSAL reversing settlement restores drawer and payable journal',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const expenseId = 'm01-w2-expense-settlement-reversal';
      const amount = 45.0;
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: expenseId,
          title: 'M01 W2 expense settlement reversal',
          category: 'General',
          amount: amount,
          date: DateTime.utc(2045, 3, 14),
          notes: 'Settlement reversal fixture',
        ),
      );
      await store.commerce.postExpense(expenseId, paidInCash: false);
      final db = SqliteMigrationManager.database!;
      final identity = store.runtime.identity;
      const drawerId = 'm01-w2-expense-settlement-reversal-drawer';
      const sessionId = 'm01-w2-expense-settlement-reversal-session';
      const at = '2045-03-14T12:00:00.000Z';
      await db.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 100, ?, ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(drawerId),
          const Variable<String>('M01-W2-EXPENSE-SETTLE-REVERSAL'),
          const Variable<String>('M01 W2 Expense Settlement Reversal Drawer'),
          const Variable<String>(at),
          const Variable<String>(at),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
          Variable<String>(identity.deviceId),
        ],
      );
      await db.customInsert(
        '''
        INSERT INTO cash_drawer_sessions
          (id, drawer_no, cash_location_id, opened_at, status,
           opening_balance, expected_cash, store_id, branch_id)
        VALUES (?, ?, ?, ?, 'open', 100, 100, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(sessionId),
          const Variable<String>('M01-W2-EXPENSE-SETTLE-REVERSAL-SHIFT'),
          const Variable<String>(drawerId),
          const Variable<String>(at),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
        ],
      );
      final payableAccount =
          await AccountingService.resolveCreditExpensePayableAccount(expenseId);
      expect(payableAccount, isNotEmpty);
      final settlement = await CashOperationService(
        db,
        authorization: store,
      ).withdrawal(
        cashLocationId: drawerId,
        cashDrawerSessionId: sessionId,
        counterpartAccountId: payableAccount,
        amount: amount,
        notes: 'Expense credit settlement: $expenseId',
        createdBy: 'M01 W2 settlement reversal actor',
        createdByUserId: store.security.activeUser?.id ?? '',
        deviceId: identity.deviceId,
        branchId: identity.branchId,
        storeId: identity.storeId,
        idempotencyKey: 'm01-w2-expense-settlement-reversal-intent',
      );
      final original = await db.customSelect(
        '''
        SELECT id, direction, amount, reversal_of_id
        FROM cash_ledger_transactions
        WHERE reference_type = 'cash_withdrawal' AND reference_id = ?
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(settlement.id)],
      ).getSingle();
      final originalLedgerId = original.read<String>('id');
      expect(original.read<String>('direction'), 'out');
      expect((original.read<num>('amount')).toDouble(), amount);
      expect(original.read<String>('reversal_of_id'), '');
      expect(
        await AccountingService.calculateCashDrawerExpectedCash(sessionId),
        55,
      );
      final originalOperation = await db.customSelect(
        'SELECT journal_entry_id FROM cash_operations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(settlement.id)],
      ).getSingle();
      final originalJournalId = originalOperation.read<String>('journal_entry_id');

      expect(
        await CashReversalService(db).reverseReference(
          referenceType: 'cash_withdrawal',
          referenceId: settlement.id,
          reason: 'M01 W2 restore expense payable',
          createdBy: 'M01 W2 settlement reversal actor',
          createdByUserId: store.security.activeUser?.id ?? '',
          deviceId: identity.deviceId,
        ),
        1,
      );

      final reversal = await db.customSelect(
        '''
        SELECT id, direction, amount, reversal_of_id, reference_type, reference_id
        FROM cash_ledger_transactions
        WHERE reversal_of_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(originalLedgerId)],
      ).getSingle();
      expect(reversal.read<String>('direction'), 'in');
      expect((reversal.read<num>('amount')).toDouble(), amount);
      expect(reversal.read<String>('reversal_of_id'), originalLedgerId);
      expect(reversal.read<String>('reference_type'), 'cash_withdrawal_reversal');
      expect(reversal.read<String>('reference_id'), settlement.id);
      expect(
        await AccountingService.calculateCashDrawerExpectedCash(sessionId),
        100,
      );
      final location = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect((location.read<num>('current_balance')).toDouble(), 100);
      final operation = await db.customSelect(
        'SELECT status, reversal_reason FROM cash_operations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(settlement.id)],
      ).getSingle();
      expect(operation.read<String>('status'), 'reversed');
      expect(
        operation.read<String>('reversal_reason'),
        'M01 W2 restore expense payable',
      );
      final journals = await db.customSelect(
        '''
        SELECT id, status, reversed_entry_id
        FROM journal_entries
        WHERE deleted_at = '' AND (id = ? OR reversed_entry_id = ?)
        ORDER BY id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(originalJournalId),
          Variable<String>(originalJournalId),
        ],
      ).get();
      expect(journals, hasLength(2));
      expect(
        journals.map((row) => row.read<String>('status')),
        containsAll(<String>['reversed', 'posted']),
      );
    },
  );
}
