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
    'AUD-T01C-M01-W2-EXP007-FAILURE-ATOMICITY journal reversal failure leaves expense posted',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const expenseId = 'm01-w2-expense-cancel-atomicity';
      const amount = 27.0;
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: expenseId,
          title: 'M01 W2 expense cancel atomicity',
          category: 'General',
          amount: amount,
          date: DateTime.utc(2045, 3, 12),
          notes: 'Atomicity fixture',
        ),
      );
      await store.commerce.postExpense(expenseId, paidInCash: false);
      final db = SqliteMigrationManager.database!;
      final expenseBefore = await db.customSelect(
        'SELECT expense_status, version, cancel_reason FROM expenses WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      final originalJournal = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'expense' AND reference_id = ? AND deleted_at = '' AND status = 'posted'",
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w2_fail_expense_cancel_reversal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'expense_reversal'
          AND NEW.reference_id = '$expenseId'
        BEGIN SELECT RAISE(ABORT, 'm01-w2 injected expense reversal failure'); END
        ''');

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-expense-cancel-atomicity-manager',
          fullName: 'M01 W2 expense cancel atomicity manager',
          username: 'm01-w2-expense-cancel-atomicity-manager',
          roleId: 'm01-w2-expense-cancel-atomicity-manager-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 expense cancel atomicity manager',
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
      final expenseTitle = find.text('M01 W2 expense cancel atomicity');
      expect(expenseTitle, findsOneWidget);
      final menu = find.ancestor(
        of: expenseTitle,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(menu);
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.text(tr.text('cancel_expense')).last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('ExpenseCancelReasonField')),
        'M01 W2 injected reversal failure',
      );
      await tester.tap(find.byKey(const ValueKey('ExpenseCancelConfirmButton')));
      await tester.pumpAndSettle();

      expect(find.textContaining('m01-w2 injected expense reversal failure'),
          findsOneWidget);
      final expenseAfter = await db.customSelect(
        'SELECT expense_status, version, cancel_reason FROM expenses WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(expenseAfter.data, expenseBefore.data);
      final reversalJournals = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'expense_reversal' AND reference_id = ? AND deleted_at = ''",
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).get();
      expect(reversalJournals, isEmpty);
      final originalStillPosted = await db.customSelect(
        "SELECT status FROM journal_entries WHERE id = ?",
        variables: <Variable<Object>>[
          Variable<String>(originalJournal.read<String>('id')),
        ],
      ).getSingle();
      expect(originalStillPosted.read<String>('status'), 'posted');
      final cancelEvents = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'expense' AND entity_id = ? AND operation = 'cancel'",
        variables: const <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(cancelEvents.read<int>('count'), 0);
    },
  );
}
