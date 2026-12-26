import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-EXP007-NORMAL expense owner action cancels and reverses posted amount',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const expenseId = 'm01-w2-expense-owner-cancel';
      const amount = 27.0;
      await store.commerce.createAndPostExpensesBulk(<Expense>[
        Expense(
          id: expenseId,
          title: 'M01 W2 owner-route cancel expense',
          category: 'General',
          amount: amount,
          date: DateTime.utc(2045, 3, 12),
          notes: 'Owner-route cancellation fixture',
          status: 'Draft',
        ),
      ]);

      const actorId = 'm01-w2-expense-canceller';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 expense canceller',
          username: actorId,
          roleId: 'm01-w2-expense-canceller-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 expense canceller',
        permissions: const <AppPermission>{
          AppPermission.expensesView,
          AppPermission.expensesCancel,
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
        home: ExpensesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final expenseTitle = find.text('M01 W2 owner-route cancel expense');
      expect(expenseTitle, findsOneWidget);
      final menu = find.ancestor(
        of: expenseTitle,
        matching: find.byType(PopupMenuButton<String>),
      );
      expect(menu, findsOneWidget);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.text(tr.text('cancel_expense')).last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('ExpenseCancelReasonField')),
        'M01 W2 owner-route reason',
      );
      await tester.tap(find.byKey(const ValueKey('ExpenseCancelConfirmButton')));
      await tester.pumpAndSettle();

      final state = await SqliteMigrationManager.database!.customSelect(
        'SELECT expense_status, cancel_reason FROM expenses WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(state.read<String>('expense_status'), 'Cancelled');
      expect(state.read<String>('cancel_reason'), 'M01 W2 owner-route reason');
      final syncState = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'sync_changes_v1' "
        "UNION ALL SELECT value FROM local_key_values "
        "WHERE key = 'sync_changes_v1' LIMIT 1",
      ).getSingle();
      final syncChanges = jsonDecode(syncState.read<String>('value'))
          as List<dynamic>;
      final cancelChange = syncChanges
          .map((item) => Map<String, dynamic>.from(item as Map))
          .singleWhere((item) =>
              item['entityType'] == 'expense' &&
              item['entityId'] == expenseId &&
              item['operation'] == 'cancel');
      final cancelPayload =
          Map<String, dynamic>.from(cancelChange['payload'] as Map);
      expect(cancelPayload['status'], 'Cancelled');
      expect(cancelPayload['cancelReason'], 'M01 W2 owner-route reason');
      final cashRows = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT id, type, direction, amount, reversal_of_id
        FROM cash_ledger_transactions
        WHERE reference_id = ?
          AND reference_type IN ('expense', 'expense_reversal')
          AND deleted_at = ''
        ORDER BY reversal_of_id
        ''',
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).get();
      expect(cashRows, hasLength(2));
      final originalCash = cashRows.singleWhere(
        (row) => row.read<String>('type') == 'expense',
      );
      final reversedCash = cashRows.singleWhere(
        (row) => row.read<String>('type') == 'reversal',
      );
      expect(originalCash.read<String>('direction'), 'out');
      expect(reversedCash.read<String>('direction'), 'in');
      expect((reversedCash.read<num>('amount')).toDouble(), amount);
      expect(reversedCash.read<String>('reversal_of_id'),
          originalCash.read<String>('id'));
      final reversal = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT SUM(original_line.debit) AS original_debit,
               SUM(original_line.credit) AS original_credit,
               SUM(reverse_line.debit) AS reverse_debit,
               SUM(reverse_line.credit) AS reverse_credit
        FROM journal_entries reverse
        JOIN journal_entries original ON original.id = reverse.reversed_entry_id
        JOIN journal_lines original_line ON original_line.entry_id = original.id
        JOIN journal_lines reverse_line
          ON reverse_line.entry_id = reverse.id
         AND reverse_line.account_id = original_line.account_id
        WHERE original.reference_type = 'expense' AND original.reference_id = ?
          AND reverse.status = 'posted' AND reverse.deleted_at = ''
        ''',
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingleOrNull();
      expect(reversal, isNotNull);
      expect((reversal!.read<num>('original_debit')).toDouble() +
          (reversal.read<num>('original_credit')).toDouble(), amount);
      expect((reversal.read<num>('reverse_debit')).toDouble(),
          (reversal.read<num>('original_credit')).toDouble());
      expect((reversal.read<num>('reverse_credit')).toDouble(),
          (reversal.read<num>('original_debit')).toDouble());
    },
  );
}
