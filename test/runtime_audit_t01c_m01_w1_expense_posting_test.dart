import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapExpensesPage(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'Expenses page posts a draft to credit with exact accounting rows',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const expenseId = 'm01-w1-expense-post-credit';
      final store = await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(
          Expense(
            id: expenseId,
            title: 'M01 W1 credit posting expense',
            category: 'Office',
            amount: 23.5,
            date: DateTime.utc(2026, 6, 15),
            notes: 'M01 W1 posted expense witness',
            status: 'Draft',
          ),
        );
        return ready;
      });
      expect(store, isNotNull);
      await tester.pumpWidget(_wrapExpensesPage(ExpensesPage(store: store!)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final card = find.ancestor(
        of: find.text('M01 W1 credit posting expense'),
        matching: find.byType(Card),
      );
      expect(card, findsOneWidget);
      final actions = find.descendant(
        of: card,
        matching: find.byType(PopupMenuButton<String>),
      );
      expect(actions, findsOneWidget);
      await tester.tap(actions);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('post_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('ExpensePostCreditButton')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, 'Post'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final posted = store.commerce.expenses.singleWhere(
        (expense) => expense.id == expenseId,
      );
      expect(posted.isPosted, isTrue);
      final db = SqliteMigrationManager.database!;
      final persisted = await db.customSelect(
        'SELECT expense_status, payload_json FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(persisted.read<String>('expense_status'), 'Posted');
      final payload = jsonDecode(
        persisted.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect(payload['id'], expenseId);
      expect(payload['status'], 'Posted');

      final entries = await db.customSelect(
        "SELECT id, status FROM journal_entries "
        "WHERE reference_type = 'expense' AND reference_id = ? "
        "AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).get();
      expect(entries, hasLength(1));
      expect(entries.single.read<String>('status'), 'posted');
      final lines = await db.customSelect(
        'SELECT debit, credit FROM journal_lines WHERE entry_id = ? '
        'ORDER BY line_no',
        variables: <Variable<Object>>[Variable<String>(entries.single.read<String>('id'))],
      ).get();
      expect(lines, hasLength(2));
      expect(lines.first.read<double>('debit'), 23.5);
      expect(lines.first.read<double>('credit'), 0);
      expect(lines.last.read<double>('debit'), 0);
      expect(lines.last.read<double>('credit'), 23.5);
      expect(tester.takeException(), isNull);
    },
  );
}
