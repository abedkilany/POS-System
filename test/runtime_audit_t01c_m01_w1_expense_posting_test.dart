import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';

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
      final drawerBalancesBefore = await SqliteMigrationManager.database!
          .customSelect(
            'SELECT id, current_balance FROM cash_locations ORDER BY id',
          )
          .get();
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
      Future<Map<String, int>> sideEffectCounts() async {
        final row = await db.customSelect(
          '''
          SELECT
            (SELECT COUNT(*) FROM journal_entries
             WHERE reference_type = 'expense' AND reference_id = ?
               AND deleted_at = '') AS journal_count,
            (SELECT COUNT(*) FROM account_transactions
             WHERE reference_id = ? AND deleted_at = '') AS account_count,
            (SELECT COUNT(*) FROM cash_operations
             WHERE idempotency_key = ? AND deleted_at = '') AS operation_count,
            (SELECT COUNT(*) FROM cash_ledger_transactions
             WHERE reference_type = 'expense' AND reference_id = ?
               AND deleted_at = '') AS cash_ledger_count
          ''',
          variables: <Variable<Object>>[
            Variable<String>(expenseId),
            Variable<String>(expenseId),
            Variable<String>('expense:$expenseId'),
            Variable<String>(expenseId),
          ],
        ).getSingle();
        return <String, int>{
          'journal': row.read<int>('journal_count'),
          'account': row.read<int>('account_count'),
          'operation': row.read<int>('operation_count'),
          'cash_ledger': row.read<int>('cash_ledger_count'),
        };
      }

      final beforeRetry = await sideEffectCounts();
      await store.commerce.postExpense(expenseId, paidInCash: false);
      expect(await sideEffectCounts(), beforeRetry);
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
      final expenseAccount =
          await AccountingService.resolveAccountRole('office_expense');
      final payableAccount =
          await AccountingService.resolveAccountRole('accounts_payable');
      expect(lines.first.read<String>('account_id'), expenseAccount);
      expect(lines.first.read<double>('debit'), 23.5);
      expect(lines.first.read<double>('credit'), 0);
      expect(lines.last.read<String>('account_id'), payableAccount);
      expect(lines.last.read<double>('debit'), 0);
      expect(lines.last.read<double>('credit'), 23.5);

      final accountTransactions = await db.customSelect(
        "SELECT account_type, account_id, transaction_type, reference_id, "
        'debit, credit FROM account_transactions WHERE reference_id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).get();
      expect(accountTransactions, hasLength(1));
      expect(accountTransactions.single.read<String>('account_type'), 'supplier');
      expect(accountTransactions.single.read<String>('account_id'), expenseId);
      expect(accountTransactions.single.read<String>('transaction_type'), 'expense');
      expect(accountTransactions.single.read<double>('debit'), 23.5);
      expect(accountTransactions.single.read<double>('credit'), 0);
      final cashOperations = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM cash_operations '
        "WHERE idempotency_key = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>('expense:$expenseId')],
      ).getSingle();
      expect(cashOperations.read<int>('row_count'), 0);
      final cashLedgerRows = await db.customSelect(
        "SELECT COUNT(*) AS row_count FROM cash_ledger_transactions "
        "WHERE reference_type = 'expense' AND reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(cashLedgerRows.read<int>('row_count'), 0);
      final drawerBalancesAfter = await db.customSelect(
        'SELECT id, current_balance FROM cash_locations ORDER BY id',
      ).get();
      expect(
        drawerBalancesAfter.map((row) => row.data).toList(),
        drawerBalancesBefore.map((row) => row.data).toList(),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'expense viewer cannot access draft posting action',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const expenseId = 'm01-w1-expense-post-viewer';
      final store = await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(
          Expense(
            id: expenseId,
            title: 'M01 W1 view-only draft expense',
            category: 'Office',
            amount: 23.5,
            date: DateTime.utc(2026, 6, 15),
            notes: 'M01 W1 permission witness',
            status: 'Draft',
          ),
        );
        const grants = <String>{AppPermission.expensesView};
        await ready.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w1-expense-viewer',
            fullName: 'M01 W1 expense viewer',
            username: 'm01-w1-expense-viewer',
            roleId: 'm01-w1-expense-viewer-role',
            passwordHash: '',
            extraPermissions: grants,
          ),
          currentRole: 'M01 W1 expense viewer',
          permissions: grants,
          rememberLogin: false,
        );
        return ready;
      });
      await tester.pumpWidget(_wrapExpensesPage(ExpensesPage(store: store!)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final card = find.ancestor(
        of: find.text('M01 W1 view-only draft expense'),
        matching: find.byType(Card),
      );
      expect(card, findsOneWidget);
      final actions = find.descendant(
        of: card,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(actions);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('post_expense')), findsNothing);
      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT expense_status FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(persisted.read<String>('expense_status'), 'Draft');
      final journals = await SqliteMigrationManager.database!.customSelect(
        "SELECT COUNT(*) AS row_count FROM journal_entries "
        "WHERE reference_type = 'expense' AND reference_id = ?",
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(journals.read<int>('row_count'), 0);
    },
  );

  testWidgets(
    'failed expense posting leaves draft and financial ledgers unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const expenseId = 'm01-w1-expense-post-failure';
      final store = await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(
          Expense(
            id: expenseId,
            title: 'M01 W1 failed posting expense',
            category: 'Office',
            amount: 23.5,
            date: DateTime.utc(2026, 6, 15),
            notes: 'M01 W1 failure atomicity witness',
            status: 'Draft',
          ),
        );
        return ready;
      });
      await tester.pumpWidget(_wrapExpensesPage(ExpensesPage(store: store!)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final card = find.ancestor(
        of: find.text('M01 W1 failed posting expense'),
        matching: find.byType(Card),
      );
      final actions = find.descendant(
        of: card,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(actions);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('post_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('ExpensePostCreditButton')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w1_fail_credit_expense_post
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'expense'
        BEGIN SELECT RAISE(ABORT, 'injected expense posting failure'); END
      ''');
      try {
        await tester.tap(find.widgetWithText(FilledButton, 'Post'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_fail_credit_expense_post',
        );
      }
      final inMemory = store.commerce.expenses.singleWhere(
        (expense) => expense.id == expenseId,
      );
      expect(inMemory.isDraft, isTrue);
      final persisted = await db.customSelect(
        'SELECT expense_status, payload_json FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(persisted.read<String>('expense_status'), 'Draft');
      expect(
        (jsonDecode(persisted.read<String>('payload_json'))
            as Map<String, dynamic>)['status'],
        'Draft',
      );
      for (final table in <String>[
        'journal_entries',
        'account_transactions',
        'cash_ledger_transactions',
      ]) {
        final count = await db.customSelect(
          'SELECT COUNT(*) AS row_count FROM $table WHERE reference_id = ?',
          variables: <Variable<Object>>[Variable<String>(expenseId)],
        ).getSingle();
        expect(count.read<int>('row_count'), 0, reason: table);
      }
      final journalLines = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM journal_lines WHERE entry_id IN '
        "(SELECT id FROM journal_entries WHERE reference_type = 'expense' "
        'AND reference_id = ?)',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(journalLines.read<int>('row_count'), 0);
      final cashOperations = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM cash_operations '
        "WHERE idempotency_key = 'expense:$expenseId' AND deleted_at = ''",
      ).getSingle();
      expect(cashOperations.read<int>('row_count'), 0);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'posted credit expense edit rebuilds the payable journal at new amount',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const expenseId = 'm01-w1-posted-expense-edit';
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: expenseId,
          title: 'M01 W1 posted expense edit',
          category: 'Office',
          amount: 23.5,
          date: DateTime.utc(2026, 6, 15),
          notes: 'M01 W1 posted edit witness',
          status: 'Draft',
        ),
      );
      await store.commerce.postExpense(expenseId, paidInCash: false);
      final before = store.commerce.expenses.singleWhere(
        (expense) => expense.id == expenseId,
      );
      expect(before.isPosted, isTrue);
      final db = SqliteMigrationManager.database!;
      final persistedBeforeInvalid = await db.customSelect(
        'SELECT expense_status, version, amount FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      final journalCountBeforeInvalid = await db.customSelect(
        "SELECT COUNT(*) AS row_count FROM journal_entries "
        "WHERE reference_type = 'expense' AND "
        "(reference_id = ? OR reference_id LIKE ?) AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(expenseId),
          Variable<String>('$expenseId:expense_edit:%'),
        ],
      ).getSingle();
      await expectLater(
        store.commerce.editPostedExpense(
          expenseId: expenseId,
          expectedVersion: before.version,
          amount: 0,
        ),
        throwsArgumentError,
      );
      final persistedAfterInvalid = await db.customSelect(
        'SELECT expense_status, version, amount FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(persistedAfterInvalid.data, persistedBeforeInvalid.data);
      final journalCountAfterInvalid = await db.customSelect(
        "SELECT COUNT(*) AS row_count FROM journal_entries "
        "WHERE reference_type = 'expense' AND "
        "(reference_id = ? OR reference_id LIKE ?) AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(expenseId),
          Variable<String>('$expenseId:expense_edit:%'),
        ],
      ).getSingle();
      expect(journalCountAfterInvalid.data, journalCountBeforeInvalid.data);
      final stillPosted = store.commerce.expenses.singleWhere(
        (expense) => expense.id == expenseId,
      );
      expect(stillPosted.isPosted, isTrue);
      expect(stillPosted.version, before.version);

      final expenseBeforeInjectedFailure = await db.customSelect(
        'SELECT expense_status, version, amount, payload_json '
        'FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      final journalsBeforeInjectedFailure = await db.customSelect(
        'SELECT id, reference_id, reversed_entry_id, status FROM journal_entries '
        'WHERE reference_id = ? OR reversed_entry_id IN '
        '(SELECT id FROM journal_entries WHERE reference_id = ?)',
        variables: <Variable<Object>>[
          Variable<String>(expenseId),
          Variable<String>(expenseId),
        ],
      ).get();
      final accountsBeforeInjectedFailure = await db.customSelect(
        'SELECT id, reference_id, debit, credit FROM account_transactions '
        'WHERE reference_id = ? ORDER BY id',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).get();
      final failingEditReference =
          '$expenseId:expense_edit:v${before.version + 1}';
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w1_fail_posted_expense_repost
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'expense'
          AND NEW.reference_id = '$failingEditReference'
        BEGIN SELECT RAISE(ABORT, 'injected posted expense repost failure'); END
      ''');
      try {
        await expectLater(
          store.commerce.editPostedExpense(
            expenseId: expenseId,
            expectedVersion: before.version,
            amount: 31.25,
            notes: 'M01 W1 injected repost failure',
          ),
          throwsA(anything),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_fail_posted_expense_repost',
        );
      }
      final expenseAfterInjectedFailure = await db.customSelect(
        'SELECT expense_status, version, amount, payload_json '
        'FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(expenseAfterInjectedFailure.data, expenseBeforeInjectedFailure.data);
      final journalsAfterInjectedFailure = await db.customSelect(
        'SELECT id, reference_id, reversed_entry_id, status FROM journal_entries '
        'WHERE reference_id = ? OR reversed_entry_id IN '
        '(SELECT id FROM journal_entries WHERE reference_id = ?)',
        variables: <Variable<Object>>[
          Variable<String>(expenseId),
          Variable<String>(expenseId),
        ],
      ).get();
      expect(
        journalsAfterInjectedFailure.map((row) => row.data).toList(),
        journalsBeforeInjectedFailure.map((row) => row.data).toList(),
      );
      final accountsAfterInjectedFailure = await db.customSelect(
        'SELECT id, reference_id, debit, credit FROM account_transactions '
        'WHERE reference_id = ? ORDER BY id',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).get();
      expect(
        accountsAfterInjectedFailure.map((row) => row.data).toList(),
        accountsBeforeInjectedFailure.map((row) => row.data).toList(),
      );
      final stillPostedAfterFailure = store.commerce.expenses.singleWhere(
        (expense) => expense.id == expenseId,
      );
      expect(stillPostedAfterFailure.isPosted, isTrue);
      expect(stillPostedAfterFailure.version, before.version);
      expect(stillPostedAfterFailure.amount, before.amount);

      final edited = await store.commerce.editPostedExpense(
        expenseId: expenseId,
        expectedVersion: before.version,
        amount: 31.25,
        notes: 'M01 W1 posted edit witness, revised',
      );
      expect(edited.id, expenseId);
      expect(edited.isPosted, isTrue);
      expect(edited.version, before.version + 1);
      expect(edited.amount, 31.25);

      final persisted = await db.customSelect(
        'SELECT expense_status, version, amount FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(persisted.read<String>('expense_status'), 'Posted');
      expect(persisted.read<int>('version'), before.version + 1);
      expect(persisted.read<double>('amount'), 31.25);
      final originalJournal = await db.customSelect(
        "SELECT id, status FROM journal_entries "
        "WHERE reference_type = 'expense' AND reference_id = ? "
        "AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      final revisedReference = '$expenseId:expense_edit:v${edited.version}';
      final revisedJournal = await db.customSelect(
        "SELECT id, status FROM journal_entries "
        "WHERE reference_type = 'expense' AND reference_id = ? "
        "AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(revisedReference)],
      ).getSingle();
      expect(revisedJournal.read<String>('status'), 'posted');
      final reversal = await db.customSelect(
        'SELECT id, reversed_entry_id FROM journal_entries '
        "WHERE reversed_entry_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(originalJournal.read<String>('id')),
        ],
      ).getSingle();
      expect(
        reversal.read<String>('reversed_entry_id'),
        originalJournal.read<String>('id'),
      );

      final expenseAccount =
          await AccountingService.resolveAccountRole('office_expense');
      final payableAccount =
          await AccountingService.resolveAccountRole('accounts_payable');
      final revisedLines = await db.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines '
        'WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[
          Variable<String>(revisedJournal.read<String>('id')),
        ],
      ).get();
      expect(revisedLines, hasLength(2));
      expect(revisedLines.first.read<String>('account_id'), expenseAccount);
      expect(revisedLines.first.read<double>('debit'), 31.25);
      expect(revisedLines.first.read<double>('credit'), 0);
      expect(revisedLines.last.read<String>('account_id'), payableAccount);
      expect(revisedLines.last.read<double>('debit'), 0);
      expect(revisedLines.last.read<double>('credit'), 31.25);
      final accountTransactions = await db.customSelect(
        'SELECT reference_id, debit, credit FROM account_transactions '
        "WHERE reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).get();
      expect(
        accountTransactions.any(
          (row) => (row.data['debit'] as num).toDouble() == 31.25,
        ),
        isTrue,
      );
    },
  );

  test(
    'credit expense cancellation retains the linked accounting reversal',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const expenseId = 'm01-w1-credit-expense-reversal';
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: expenseId,
          title: 'M01 W1 credit expense reversal',
          category: 'Office',
          amount: 18.75,
          date: DateTime.utc(2026, 6, 15),
          notes: 'M01 W1 reversal witness',
          status: 'Draft',
        ),
      );
      await store.commerce.postExpense(expenseId, paidInCash: false);
      final db = SqliteMigrationManager.database!;
      final originalJournal = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'expense' "
        "AND reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      await store.commerce.cancelExpense(
        expenseId,
        reason: 'M01 W1 credit expense reversal witness',
      );
      final inMemory = store.commerce.expenses.singleWhere(
        (expense) => expense.id == expenseId,
      );
      expect(inMemory.isCancelled, isTrue);
      final persisted = await db.customSelect(
        'SELECT expense_status FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(persisted.read<String>('expense_status'), 'Cancelled');
      final reversal = await db.customSelect(
        "SELECT id, reversed_entry_id, status FROM journal_entries "
        "WHERE reversed_entry_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(originalJournal.read<String>('id')),
        ],
      ).getSingle();
      expect(reversal.read<String>('reversed_entry_id'),
          originalJournal.read<String>('id'));
      expect(reversal.read<String>('status'), 'posted');
      final reversalLines = await db.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines '
        'WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[
          Variable<String>(reversal.read<String>('id')),
        ],
      ).get();
      expect(reversalLines, hasLength(2));
      final expenseAccount =
          await AccountingService.resolveAccountRole('office_expense');
      final payableAccount =
          await AccountingService.resolveAccountRole('accounts_payable');
      expect(reversalLines.first.read<String>('account_id'), expenseAccount);
      expect(reversalLines.first.read<double>('debit'), 0);
      expect(reversalLines.first.read<double>('credit'), 18.75);
      expect(reversalLines.last.read<String>('account_id'), payableAccount);
      expect(reversalLines.last.read<double>('debit'), 18.75);
      expect(reversalLines.last.read<double>('credit'), 0);
      final cashRows = await db.customSelect(
        "SELECT COUNT(*) AS row_count FROM cash_operations "
        "WHERE idempotency_key = ?",
        variables: <Variable<Object>>[
          Variable<String>('expense:$expenseId'),
        ],
      ).getSingle();
      expect(cashRows.read<int>('row_count'), 0);
    },
  );
}
