import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _ExpensePrintObserver extends PrintingPlatform {
  _ExpensePrintObserver({this.failLayout = false});

  final bool failLayout;
  int calls = 0;
  final outputs = <Uint8List>[];

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String name,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
    bool windowsModernDialog,
  ) async {
    calls += 1;
    if (failLayout) throw StateError('injected printing platform failure');
    outputs.add(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only expense print dispatch is observed.');
}

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: ExpensesPage(store: store)),
    );

Future<void> _setExpenseViewer(AppStore store) async {
  const permissions = <String>{AppPermission.expensesView};
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'm01-w3-exp011-viewer',
      fullName: 'W3 Expense Viewer',
      username: 'm01-w3-exp011-viewer',
      roleId: 'm01-w3-exp011-viewer',
      passwordHash: '',
      extraPermissions: permissions,
    ),
    currentRole: 'W3 Expense Viewer',
    permissions: permissions,
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-EXP011-NORMAL
  // AUD-T01C-M01-W3-EXP011-CALCULATION
  // AUD-T01C-M01-W3-EXP011-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-EXP011-RETRY_IDEMPOTENCY
  testWidgets(
    'expense card print emits a PDF for the selected persisted expense and leaves its amount unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'm01-w3-exp011-expense',
          title: 'W3 Printed Invoice Fee',
          category: 'Office',
          amount: 12.5,
          originalAmount: 13750,
          originalCurrency: 'LBP',
          date: DateTime(2026, 2, 11),
          notes: 'expense PDF fixture',
          status: 'Posted',
        ));
        await _setExpenseViewer(ready);
        return ready;
      }))!;

      final observer = _ExpensePrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      expect(find.text('W3 Printed Invoice Fee'), findsOneWidget);
      final expense = store.commerce.expenses
          .singleWhere((item) => item.id == 'm01-w3-exp011-expense');
      final expectedAmount = formatCurrency(
        expense.originalAmount ?? expense.amount,
        currency: expense.originalCurrency,
      );
      final expectedReferenceAmount =
          formatUsdReferenceAmount(expense.amount, store.runtime.profile);
      expect(find.text('$expectedAmount • $expectedReferenceAmount'), findsOneWidget);

      final before = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT title, category, amount, original_amount '
            'FROM expenses WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>('m01-w3-exp011-expense'),
            ],
          ).getSingle());
      expect(before!.data['amount'], 12.5);
      expect(before.data['original_amount'], 13750);

      await tester.tap(find.byTooltip(tr.text('print_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      expect(observer.outputs, hasLength(1));
      expect(String.fromCharCodes(observer.outputs.single), startsWith('%PDF-'));
      expect(observer.outputs.single.length, greaterThan(400));

      await tester.tap(find.byTooltip(tr.text('print_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2);
      expect(observer.outputs, hasLength(2));

      final after = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT title, category, amount, original_amount '
            'FROM expenses WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>('m01-w3-exp011-expense'),
            ],
          ).getSingle());
      expect(after!.data, before.data);
      expect(tester.takeException(), isNull);
    },
  );

  // AUD-T01C-M01-W3-EXP011-INVALID-BOUNDARY-PLATFORM-FAILURE
  testWidgets(
    'expense print platform failure shows an error and preserves the expense',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'm01-w3-exp011-print-failure',
          title: 'W3 Print Failure Fixture',
          category: 'Office',
          amount: 12.5,
          originalAmount: 1250,
          originalCurrency: 'USD',
          date: DateTime(2026, 2, 11),
          notes: 'preserve after platform failure',
          status: 'Posted',
        ));
        await _setExpenseViewer(ready);
        return ready;
      }))!;

      final observer = _ExpensePrintObserver(failLayout: true);
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final row = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT title, amount, original_amount FROM expenses WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>('m01-w3-exp011-print-failure'),
            ],
          ).getSingle());
      final before = row!.data;

      await tester.tap(find.byTooltip(tr.text('print_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      expect(find.byType(SnackBar), findsOneWidget);
      final after = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT title, amount, original_amount FROM expenses WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>('m01-w3-exp011-print-failure'),
            ],
          ).getSingle());
      expect(after!.data, before);
      expect(tester.takeException(), isNull);
    },
  );

  // AUD-T01C-M01-W3-EXP011-INVALID-BOUNDARY-EMPTY-SOURCE
  testWidgets(
    'empty expense source exposes no individual print action',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setExpenseViewer(ready);
        return ready;
      }))!;
      final observer = _ExpensePrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final count = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT COUNT(*) AS n FROM expenses WHERE deleted_at = \'\'',
          ).getSingle());
      expect(count!.read<int>('n'), 0);
      expect(find.byTooltip(tr.text('print_expense')), findsNothing);
      expect(observer.calls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  // AUD-T01C-M01-W3-EXP010-PERMISSIONS
  testWidgets(
    'expense statement remains available to a view-only expense actor',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'm01-w3-exp010-permission-expense',
          title: 'W3 Statement Permission Fixture',
          category: 'Office',
          amount: 15,
          originalAmount: 1500,
          originalCurrency: 'USD',
          date: DateTime.now(),
          notes: 'view-only statement permission fixture',
          status: 'Posted',
        ));
        await _setExpenseViewer(ready);
        return ready;
      }))!;
      final observer = _ExpensePrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final statementButton = find.ancestor(
        of: find.text(tr.text('print_expense_statement')),
        matching: find.byType(OutlinedButton),
      );
      expect(statementButton, findsOneWidget);
      expect(tester.widget<OutlinedButton>(statementButton).onPressed,
          isNotNull);

      await tester.tap(statementButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      if (find.text('Expense account filter').evaluate().isNotEmpty) {
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      expect(observer.calls, 1);
      expect(observer.outputs, hasLength(1));
      expect(String.fromCharCodes(observer.outputs.single), startsWith('%PDF-'));
      expect(tester.takeException(), isNull);
    },
  );

  // AUD-T01C-M01-W3-EXP010-INVALID-BOUNDARY-EMPTY-RANGE
  testWidgets(
    'expense statement dispatch tolerates a date range with no source rows',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'm01-w3-exp010-empty-range-expense',
          title: 'W3 Excluded Statement Fixture',
          category: 'Office',
          amount: 15,
          originalAmount: 1500,
          originalCurrency: 'USD',
          date: DateTime(2001, 1, 1),
          notes: 'outside current default statement range',
          status: 'Posted',
        ));
        await _setExpenseViewer(ready);
        return ready;
      }))!;
      final observer = _ExpensePrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final before = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT COUNT(*) AS row_count, amount FROM expenses '
            'WHERE id = ?',
            variables: const <Variable<Object>>[
              Variable<String>('m01-w3-exp010-empty-range-expense'),
            ],
          ).getSingle());
      expect(before!.read<int>('row_count'), 1);
      expect(before.read<double>('amount'), 15);

      await tester.tap(find.text(tr.text('print_expense_statement')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      if (find.text('Expense account filter').evaluate().isNotEmpty) {
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      expect(observer.calls, 1);
      expect(observer.outputs, hasLength(1));
      expect(String.fromCharCodes(observer.outputs.single), startsWith('%PDF-'));
      final after = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT COUNT(*) AS row_count, amount FROM expenses '
            'WHERE id = ?',
            variables: const <Variable<Object>>[
              Variable<String>('m01-w3-exp010-empty-range-expense'),
            ],
          ).getSingle());
      expect(after!.data, before.data);
      expect(tester.takeException(), isNull);
    },
  );
}
