import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-EXP008-FAILURE-ATOMICITY withdrawal journal failure leaves settlement absent',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const expenseId = 'm01-w2-expense-settlement-atomicity';
      const amount = 45.0;
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: expenseId,
          title: 'M01 W2 expense settlement atomicity',
          category: 'General',
          amount: amount,
          date: DateTime.utc(2045, 3, 14),
          notes: 'Settlement atomicity fixture',
        ),
      );
      await store.commerce.postExpense(expenseId, paidInCash: false);
      final db = SqliteMigrationManager.database!;
      final identity = store.runtime.identity;
      const drawerId = 'm01-w2-expense-settlement-atomicity-drawer';
      const sessionId = 'm01-w2-expense-settlement-atomicity-session';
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
          const Variable<String>('M01-W2-EXPENSE-SETTLE-ATOMICITY'),
          const Variable<String>('M01 W2 Expense Settlement Atomicity Drawer'),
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
          const Variable<String>('M01-W2-EXPENSE-SETTLE-ATOMICITY-SHIFT'),
          const Variable<String>(drawerId),
          const Variable<String>(at),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
        ],
      );
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w2_fail_expense_settlement_journal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'cash_withdrawal'
        BEGIN SELECT RAISE(ABORT, 'm01-w2 injected settlement journal failure'); END
        ''');
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-expense-settlement-atomicity-manager',
          fullName: 'M01 W2 expense settlement atomicity manager',
          username: 'm01-w2-expense-settlement-atomicity-manager',
          roleId: 'm01-w2-expense-settlement-atomicity-manager-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 expense settlement atomicity manager',
        permissions: const <AppPermission>{
          AppPermission.cashBoxManage,
          AppPermission.expensesManage,
        },
        rememberLogin: false,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: CashPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('More cash operations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Expenses').last);
      await tester.pumpAndSettle();
      expect(find.text('Expense disbursement'), findsOneWidget);
      final amountField =
          find.byKey(const ValueKey('ExpenseDisbursementAmountField'));
      expect(tester.widget<TextFormField>(amountField).controller?.text, '45.00');
      await tester.tap(find.widgetWithText(FilledButton, 'Disburse'));
      await tester.pumpAndSettle();

      expect(find.textContaining('m01-w2 injected settlement journal failure'),
          findsOneWidget);
      final operationCount = await db.customSelect(
        'SELECT COUNT(*) AS count FROM cash_operations WHERE cash_location_id = ?',
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect(operationCount.read<int>('count'), 0);
      final ledgerCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM cash_ledger_transactions WHERE cash_location_id = ? AND type = 'cash_withdrawal'",
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect(ledgerCount.read<int>('count'), 0);
      final journalCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'cash_withdrawal'",
      ).getSingle();
      expect(journalCount.read<int>('count'), 0);
      final balance = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect((balance.read<num>('current_balance')).toDouble(), 100);
      final expense = await db.customSelect(
        'SELECT expense_status, amount FROM expenses WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(expense.read<String>('expense_status'), 'Posted');
      expect((expense.read<num>('amount')).toDouble(), amount);
    },
  );
}
