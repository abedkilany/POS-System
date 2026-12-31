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
    'AUD-T01C-M01-W2-EXP008-NORMAL cash owner action settles approved credit expense',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const actorId = 'm01-w2-expense-settlement-manager';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 expense settlement manager',
          username: actorId,
          roleId: 'm01-w2-expense-settlement-manager-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 expense settlement manager',
        permissions: const <AppPermission>{
          AppPermission.cashBoxManage,
          AppPermission.expensesManage,
        },
        rememberLogin: false,
      );

      const expenseId = 'm01-w2-credit-expense-settlement';
      const amount = 45.0;
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: expenseId,
          title: 'M01 W2 credit expense settlement',
          category: 'General',
          amount: amount,
          date: DateTime.utc(2045, 3, 14),
          notes: 'Credit settlement fixture',
        ),
      );
      await store.commerce.postExpense(expenseId, paidInCash: false);

      final identity = store.runtime.identity;
      const drawerId = 'm01-w2-expense-settlement-drawer';
      const sessionId = 'm01-w2-expense-settlement-session';
      const at = '2045-03-14T12:00:00.000Z';
      await SqliteMigrationManager.database!.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 100, ?, ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(drawerId),
          const Variable<String>('M01-W2-EXPENSE-SETTLEMENT'),
          const Variable<String>('M01 W2 Expense Settlement Drawer'),
          const Variable<String>(at),
          const Variable<String>(at),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
          Variable<String>(identity.deviceId),
        ],
      );
      await SqliteMigrationManager.database!.customInsert(
        '''
        INSERT INTO cash_drawer_sessions
          (id, drawer_no, cash_location_id, opened_at, status,
           opening_balance, expected_cash, store_id, branch_id)
        VALUES (?, ?, ?, ?, 'open', 100, 100, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(sessionId),
          const Variable<String>('M01-W2-EXPENSE-SETTLEMENT-SHIFT'),
          const Variable<String>(drawerId),
          const Variable<String>(at),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
        ],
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
      final amountField = find.byKey(const ValueKey('ExpenseDisbursementAmountField'));
      expect(tester.widget<TextFormField>(amountField).controller?.text, '45.00');
      await tester.tap(find.widgetWithText(FilledButton, 'Disburse'));
      await tester.pumpAndSettle();

      final operation = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT id, amount, status FROM cash_operations
        WHERE idempotency_key LIKE 'expense-credit-settlement:${expenseId}:%'
          AND cash_location_id = ?
        ''',
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      final operationId = operation.read<String>('id');
      expect((operation.read<num>('amount')).toDouble(), amount);
      expect(operation.read<String>('status'), 'posted');
      final ledger = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT direction, amount, reference_id FROM cash_ledger_transactions
        WHERE reference_id = ? AND cash_location_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(operationId),
          const Variable<String>(drawerId),
        ],
      ).getSingle();
      expect(ledger.read<String>('direction'), 'out');
      expect((ledger.read<num>('amount')).toDouble(), amount);
      expect(ledger.read<String>('reference_id'), operationId);
      final balance = await SqliteMigrationManager.database!.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect((balance.read<num>('current_balance')).toDouble(), 55);
    },
  );
}
