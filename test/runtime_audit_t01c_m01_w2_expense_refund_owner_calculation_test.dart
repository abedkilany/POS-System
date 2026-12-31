import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W2-EXP009-CALC-OWNER
  test(
    'owner cash refund caps requested value from posted expense and persisted payment',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final identity = store.runtime.identity;
      final deviceId = identity.deviceId;
      await AccountingService.createCashLocation(
        name: 'M01 W2 expense refund drawer',
        type: 'cash_drawer',
        code: 'M01-W2-EXP009-OWNER',
        accountId: 'acc_cash',
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: deviceId,
      );
      final location = await database.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'M01-W2-EXP009-OWNER'",
      ).getSingle();
      final cashLocationId = location.read<String>('id');
      await AccountingService.openCashDrawer(
        authorization: store,
        drawerNo: 'M01 W2 expense refund drawer',
        openingBalance: 100,
        cashLocationId: cashLocationId,
        openedBy: 'M01 W2 owner route',
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: deviceId,
      );

      await store.commerce.addOrUpdateExpense(
        Expense(
          id: 'm01-w2-exp009-owner',
          title: 'M01 W2 overpaid expense',
          category: 'Office',
          amount: 80,
          date: DateTime.utc(2026, 9, 7, 12),
          notes: 'Owner route calculation fixture',
          status: 'Draft',
        ),
      );
      await store.commerce.postExpense(
        'm01-w2-exp009-owner',
        paidInCash: true,
        cashPaidAmount: 80,
      );
      final shift = await database.customSelect(
        "SELECT id FROM cash_drawer_sessions "
        "WHERE cash_location_id = ? AND status = 'open'",
        variables: <Variable<Object>>[Variable<String>(cashLocationId)],
      ).getSingle();
      // Seed one additional persisted payment event, matching the cash-ledger
      // contract used by expense settlement, so paid cash exceeds the expense.
      await CashLedgerService(database).append(
        id: 'm01-w2-exp009-owner-extra-paid',
        type: 'expense',
        direction: 'out',
        amount: 20,
        cashLocationId: cashLocationId,
        cashDrawerSessionId: shift.read<String>('id'),
        referenceType: 'expense',
        referenceId: 'm01-w2-exp009-owner',
        referenceNumber: 'Extra expense payment',
        createdBy: 'M01 W2 owner route',
        createdByUserId: 'owner',
        deviceId: deviceId,
        branchId: identity.branchId,
        storeId: identity.storeId,
        idempotencyKey: 'expense:m01-w2-exp009-owner:extra-paid',
        occurredAt: DateTime.utc(2026, 9, 7, 12, 1),
      );
      await database.customStatement(
        'UPDATE cash_locations SET current_balance = 0 WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(cashLocationId)],
      );
      await database.customStatement(
        '''UPDATE cash_drawer_sessions SET expected_cash = 0
           WHERE cash_location_id = ? AND status = 'open' ''',
        variables: <Variable<Object>>[Variable<String>(cashLocationId)],
      );

      // Independent persisted inputs: expense amount 80 and paid cash 100.
      final persistedInputs = await database.customSelect(
        '''
        SELECT e.amount AS expense_amount,
               COALESCE(SUM(c.amount), 0) AS paid_cash
        FROM expenses e
        LEFT JOIN cash_ledger_transactions c
          ON c.type = 'expense' AND c.direction = 'out'
         AND c.reference_type = 'expense' AND c.reference_id = e.id
         AND c.deleted_at = ''
        WHERE e.id = 'm01-w2-exp009-owner' AND e.deleted_at = ''
        GROUP BY e.id
        ''',
      ).getSingle();
      expect(persistedInputs.read<double>('expense_amount'), 80);
      expect(persistedInputs.read<double>('paid_cash'), 100);

      final refunded = await store.commerce.refundExpenseCash(
        expenseId: 'm01-w2-exp009-owner',
        amount: 45,
        notes: 'Owner route cap check',
      );
      expect(refunded, 20);

      final refundRows = await database.customSelect(
        '''
        SELECT amount, direction, cash_location_id
        FROM cash_ledger_transactions
        WHERE type = 'expense_refund'
          AND reference_type = 'expense_refund'
          AND reference_id LIKE 'm01-w2-exp009-owner:%'
          AND deleted_at = ''
        ''',
      ).get();
      expect(refundRows, hasLength(1));
      expect(refundRows.single.read<double>('amount'), 20);
      expect(refundRows.single.read<String>('direction'), 'in');
      expect(refundRows.single.read<String>('cash_location_id'), cashLocationId);
      final cashBalance = await database.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(cashLocationId)],
      ).getSingle();
      expect(cashBalance.read<double>('current_balance'), 20);
    },
  );

  // AUD-T01C-M01-W2-EXP009-CROSS-OWNER
  test(
    'owner cash refund journal credits the original expense and matches cash ledger',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final identity = store.runtime.identity;
      final deviceId = identity.deviceId;
      await AccountingService.createCashLocation(
        name: 'M01 W2 cross-module refund drawer',
        type: 'cash_drawer',
        code: 'M01-W2-EXP009-CROSS',
        accountId: 'acc_cash',
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: deviceId,
      );
      final location = await database.customSelect(
        "SELECT id, account_id FROM cash_locations "
        "WHERE code = 'M01-W2-EXP009-CROSS'",
      ).getSingle();
      final cashLocationId = location.read<String>('id');
      final cashAccountId = location.read<String>('account_id');
      await AccountingService.openCashDrawer(
        authorization: store,
        drawerNo: 'M01 W2 cross-module refund drawer',
        openingBalance: 100,
        cashLocationId: cashLocationId,
        openedBy: 'M01 W2 owner route',
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: deviceId,
      );
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: 'm01-w2-exp009-cross',
          title: 'M01 W2 cross-module expense',
          category: 'Office',
          amount: 80,
          date: DateTime.utc(2026, 9, 7, 12),
          notes: 'Owner route cross-module fixture',
        ),
      );
      await store.commerce.postExpense(
        'm01-w2-exp009-cross',
        paidInCash: true,
        cashPaidAmount: 80,
      );
      final shift = await database.customSelect(
        "SELECT id FROM cash_drawer_sessions "
        "WHERE cash_location_id = ? AND status = 'open'",
        variables: <Variable<Object>>[Variable<String>(cashLocationId)],
      ).getSingle();
      await CashLedgerService(database).append(
        id: 'm01-w2-exp009-cross-extra-paid',
        type: 'expense',
        direction: 'out',
        amount: 20,
        cashLocationId: cashLocationId,
        cashDrawerSessionId: shift.read<String>('id'),
        referenceType: 'expense',
        referenceId: 'm01-w2-exp009-cross',
        referenceNumber: 'Extra expense payment',
        createdBy: 'M01 W2 owner route',
        createdByUserId: 'owner',
        deviceId: deviceId,
        branchId: identity.branchId,
        storeId: identity.storeId,
        idempotencyKey: 'expense:m01-w2-exp009-cross:extra-paid',
        occurredAt: DateTime.utc(2026, 9, 7, 12, 1),
      );
      await database.customStatement(
        'UPDATE cash_locations SET current_balance = 0 WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(cashLocationId)],
      );
      await database.customStatement(
        '''UPDATE cash_drawer_sessions SET expected_cash = 0
           WHERE cash_location_id = ? AND status = 'open' ''',
        variables: <Variable<Object>>[Variable<String>(cashLocationId)],
      );

      final originalExpenseLine = await database.customSelect(
        '''
        SELECT jl.account_id
        FROM journal_lines jl
        JOIN journal_entries je ON je.id = jl.entry_id
        WHERE je.reference_type = 'expense'
          AND je.reference_id = 'm01-w2-exp009-cross'
          AND je.status = 'posted' AND je.deleted_at = ''
          AND jl.debit > 0
        ORDER BY jl.line_no LIMIT 1
        ''',
      ).getSingle();
      final expenseAccountId = originalExpenseLine.read<String>('account_id');

      await store.commerce.refundExpenseCash(
        expenseId: 'm01-w2-exp009-cross',
        amount: 20,
        notes: 'Owner route cross-module check',
      );

      final refundLedgerRows = await database.customSelect(
        '''
        SELECT reference_id, amount, direction, cash_location_id
        FROM cash_ledger_transactions
        WHERE type = 'expense_refund' AND reference_type = 'expense_refund'
          AND reference_id LIKE 'm01-w2-exp009-cross:%' AND deleted_at = ''
        ''',
      ).get();
      expect(refundLedgerRows, hasLength(1));
      final refundLedger = refundLedgerRows.single;
      final refundReferenceId = refundLedger.read<String>('reference_id');
      expect(refundLedger.read<double>('amount'), 20);
      expect(refundLedger.read<String>('direction'), 'in');
      expect(refundLedger.read<String>('cash_location_id'), cashLocationId);

      final refundJournal = await database.customSelect(
        '''
        SELECT je.reference_id, jl.account_id, jl.debit, jl.credit
        FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'expense_refund'
          AND je.reference_id = ? AND je.status = 'posted'
          AND je.deleted_at = ''
        ORDER BY jl.line_no
        ''',
        variables: <Variable<Object>>[Variable<String>(refundReferenceId)],
      ).get();
      expect(refundJournal, hasLength(2));
      expect(
        refundJournal.every(
          (row) => row.read<String>('reference_id') == refundReferenceId,
        ),
        isTrue,
      );
      final cashDebit = refundJournal.singleWhere(
        (row) => row.read<String>('account_id') == cashAccountId,
      );
      final expenseCredit = refundJournal.singleWhere(
        (row) => row.read<String>('account_id') == expenseAccountId,
      );
      expect(cashDebit.read<double>('debit'), 20);
      expect(cashDebit.read<double>('credit'), 0);
      expect(expenseCredit.read<double>('debit'), 0);
      expect(expenseCredit.read<double>('credit'), 20);
    },
  );
}
