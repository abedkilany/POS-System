import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/core/services/expense_pdf_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/store_profile.dart';

import 'helpers/runtime_audit_pdf_text.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;
import 'runtime_audit_t01c_m03_fixture.dart';


class _ExpenseDocumentPrintObserver extends PrintingPlatform {
  int calls = 0;
  bool accepted = true;
  Object? thrown;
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
    calls++;
    final failure = thrown;
    if (failure != null) throw failure;
    outputs.add(await onLayout(format));
    return accepted;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only PDF layout dispatch is observed.');
}

Future<void> _pumpExpenses(WidgetTester tester, dynamic store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
    home: Scaffold(body: ExpensesPage(store: store)),
  ));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _finishStatementPrompts(WidgetTester tester) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  expect(find.text('Done'), findsOneWidget);
  await tester.tap(find.text('Done'));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  if (find.text('Expense account filter').evaluate().isNotEmpty) {
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'EXP-010 statement route emits a decoded report matching filtered expense rows and totals',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final now = DateTime.now();
      final expense = Expense(
        id: 't01c-exp010-statement-row',
        title: 'Expense statement semantic row',
        category: 'Rent',
        amount: 42.19,
        date: now,
        notes: 'T01C statement total fixture',
      );
      await store.commerce.addOrUpdateExpense(expense);
      await store.commerce.postExpense(expense.id, paidInCash: false);

      final observer = _ExpenseDocumentPrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);
      await _pumpExpenses(tester, store);
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('print_expense_statement'),
      ));
      await _finishStatementPrompts(tester);

      expect(observer.calls, 1);
      expect(observer.outputs, hasLength(1));
      expect(String.fromCharCodes(observer.outputs.single.take(5)), '%PDF-');
      final decoded = decodeRuntimeAuditPdfText(observer.outputs.single);
      final decodedWithoutSpacing = decoded.replaceAll(RegExp(r'\s+'), '');
      expect(decoded, contains(expense.id));
      expect(decoded, contains(expense.title));
      final expectedAmount = formatUsdReferenceAmount(
        expense.amount,
        store.runtime.profile,
      ).replaceAll(RegExp(r'\s+'), '');
      expect(decodedWithoutSpacing, contains(expectedAmount));
      expect(
        latin1.decode(observer.outputs.single, allowInvalid: true),
        contains('/ToUnicode'),
      );

      final from = DateTime(now.year, now.month, now.day);
      final to = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
      final calculation = AccountStatementPdfService.calculateExpenseStatement(
        expenses: store.commerce.expenses,
        from: from,
        to: to,
        locale: const Locale('en'),
      );
      expect(calculation.lines.map((line) => line.reference), <String>[expense.id]);
      expect(calculation.totalDebit, 42.19);
      expect(calculation.totalCredit, 0);
      expect(calculation.closingBalance, 42.19);
    },
  );

  testWidgets(
    'EXP-011 individual expense page dispatch formats LBP and retains the same accepted intent across cache reload',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final expense = Expense(
        id: 't01c-exp011-individual',
        title: 'T01C imported rent',
        category: 'Rent',
        amount: 11.1734,
        originalAmount: 1000000,
        originalCurrency: 'LBP',
        date: DateTime.utc(2026, 12, 30),
        notes: 'Generated font amount check',
        status: 'Posted',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.runtime.identity.deviceId,
      );
      await store.commerce.addOrUpdateExpense(expense);
      final persisted = store.commerce.expenses.singleWhere(
        (item) => item.id == expense.id,
      );
      final amounts = ExpensePdfService.calculateAmounts(
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(amounts.originalAmount, 1000000);
      expect(amounts.originalCurrency, 'LBP');
      expect(amounts.usdReferenceAmount, 11.1734);

      final observer = _ExpenseDocumentPrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);
      await _pumpExpenses(tester, store);
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.byTooltip(tr.text('print_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      final decoded = decodeRuntimeAuditPdfText(observer.outputs.single);
      final decodedWithoutSpacing = decoded.replaceAll(RegExp(r'\s+'), '');
      final expectedOriginal =
          amounts.formattedOriginalAmount.replaceAll(RegExp(r'\s+'), '');
      final expectedReference =
          amounts.formattedReferenceAmount.replaceAll(RegExp(r'\s+'), '');
      expect(decodedWithoutSpacing, contains(expectedOriginal));
      expect(decodedWithoutSpacing, contains(expectedReference));
      expect(decoded, contains('LBP'));
      expect(
        latin1.decode(observer.outputs.single, allowInvalid: true),
        contains('/ToUnicode'),
      );

      const requestId = 't01c-exp011-accepted-intent';
      final first = await ExpensePdfService.printExpenseWithIntent(
        requestId: requestId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(first, PrintDispatchOutcome.accepted);
      expect(observer.calls, 2);

      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      final replay = await ExpensePdfService.printExpenseWithIntent(
        requestId: requestId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(replay, PrintDispatchOutcome.accepted);
      expect(observer.calls, 2);

      observer.accepted = false;
      const retryId = 't01c-exp011-pre-dispatch-retry';
      final rejected = await ExpensePdfService.printExpenseWithIntent(
        requestId: retryId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(rejected, PrintDispatchOutcome.rejected);
      expect(observer.calls, 3);
      observer.accepted = true;
      final retry = await ExpensePdfService.printExpenseWithIntent(
        requestId: retryId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(retry, PrintDispatchOutcome.accepted);
      expect(observer.calls, 4);
      final replayAgain = await ExpensePdfService.printExpenseWithIntent(
        requestId: retryId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(replayAgain, PrintDispatchOutcome.accepted);
      expect(observer.calls, 4);

      observer.thrown = StateError('transport response was lost');
      const unknownId = 't01c-exp011-unknown-intent';
      final unknown = await ExpensePdfService.printExpenseWithIntent(
        requestId: unknownId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(unknown, PrintDispatchOutcome.unknown);
      expect(observer.calls, 5);
      observer.thrown = null;
      final unknownReplay = await ExpensePdfService.printExpenseWithIntent(
        requestId: unknownId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(unknownReplay, PrintDispatchOutcome.unknown);
      expect(observer.calls, 5);
      final freshReprint = await ExpensePdfService.printExpenseWithIntent(
        requestId: 't01c-exp011-explicit-new-intent',
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(freshReprint, PrintDispatchOutcome.accepted);
      expect(observer.calls, 6);
    },
  );

  test(
    'EXP-010 expense statement filters dates/statuses and decodes signed formatted totals from the output artifact',
    () async {
      final from = DateTime.utc(2026, 12, 1);
      final to = DateTime.utc(2026, 12, 31, 23, 59, 59);
      const profile = StoreProfile(
        name: 'EXP-010 filtered statement',
        phone: '',
        address: '',
        currency: 'USD',
        footerNote: '',
        defaultSaleInvoiceCurrency: 'USD',
      );
      final expenses = <Expense>[
        Expense(
          id: 'exp010-before-range',
          title: 'Before range',
          category: 'Rent',
          amount: 100,
          date: DateTime.utc(2026, 11, 30, 23, 59, 59),
          notes: '',
          status: 'Posted',
        ),
        Expense(
          id: 'exp010-in-range-posted',
          title: 'Included posting',
          category: 'Rent',
          amount: 42.19,
          date: DateTime.utc(2026, 12, 10, 10),
          notes: 'Expected debit',
          status: 'Posted',
        ),
        Expense(
          id: 'exp010-in-range-cancelled',
          title: 'Included reversal',
          category: 'Rent',
          amount: 5,
          date: DateTime.utc(2026, 12, 10, 11),
          notes: 'Expected credit',
          status: 'Cancelled',
        ),
        Expense(
          id: 'exp010-in-range-draft',
          title: 'Excluded draft',
          category: 'Rent',
          amount: 999,
          date: DateTime.utc(2026, 12, 11),
          notes: '',
          status: 'Draft',
        ),
        Expense(
          id: 'exp010-after-range',
          title: 'After range',
          category: 'Rent',
          amount: 200,
          date: DateTime.utc(2027, 1, 1),
          notes: '',
          status: 'Posted',
        ),
        Expense(
          id: 'exp010-deleted',
          title: 'Deleted record',
          category: 'Rent',
          amount: 8,
          date: DateTime.utc(2026, 12, 12),
          notes: '',
          status: 'Posted',
          deletedAt: DateTime.utc(2026, 12, 13),
        ),
      ];
      final calculation = AccountStatementPdfService.calculateExpenseStatement(
        expenses: expenses,
        from: from,
        to: to,
        locale: const Locale('en'),
      );
      expect(
        calculation.lines.map((line) => line.reference).toList(),
        <String>['exp010-in-range-posted', 'exp010-in-range-cancelled'],
      );
      expect(calculation.lines.map((line) => line.debit), <double>[42.19, 0]);
      expect(calculation.lines.map((line) => line.credit), <double>[0, 5]);
      expect(calculation.totalDebit, 42.19);
      expect(calculation.totalCredit, 5);
      expect(calculation.closingBalance, 37.19);

      final pdf = await AccountStatementPdfService.buildExpenseStatementPdf(
        expenses: expenses,
        from: from,
        to: to,
        profile: profile,
        accountName: 'EXP-010 filtered expense fixture',
      );
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      final decoded = decodeRuntimeAuditPdfText(pdf);
      final compact = decoded.replaceAll(RegExp(r'\s+'), '');
      expect(decoded, contains('exp010-in-range-posted'));
      expect(decoded, contains('exp010-in-range-cancelled'));
      expect(decoded, isNot(contains('exp010-before-range')));
      expect(decoded, isNot(contains('exp010-in-range-draft')));
      expect(decoded, isNot(contains('exp010-after-range')));
      expect(decoded, isNot(contains('exp010-deleted')));
      for (final amount in <double>[42.19, 5, 37.19]) {
        final formatted =
            formatUsdReferenceAmount(amount, profile).replaceAll(RegExp(r'\s+'), '');
        expect(compact, contains(formatted));
      }
    },
  );

  testWidgets(
    'EXP-010 mounted statement retains accepted intent in reopened SQLite and requires a fresh reprint',
    (tester) async {
      m03UseWideView(tester);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-exp010-'),
      ))!;
      final file = File('${directory.path}/expenses.sqlite');
      final secureValues = <String, String>{};
      Future<M03Fixture> open({bool preserve = false}) => M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
        preserveExistingIdentity: preserve,
      );
      var fixture = (await tester.runAsync(open))!;
      addTearDown(() async {
        await fixture.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });

      await tester.runAsync(() async {
        await fixture.store.commerce.addOrUpdateExpense(Expense(
          id: 'exp010-mounted-replay',
          title: 'Mounted expense statement receipt',
          category: 'Rent',
          amount: 42.19,
          date: DateTime.now(),
          notes: 'Persisted fixture',
        ));
        await fixture.store.commerce.postExpense(
          'exp010-mounted-replay',
          paidInCash: false,
        );
      });

      final observer = _ExpenseDocumentPrintObserver()..accepted = false;
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      Future<List<String>> readScalars(String pattern) async =>
          (await tester.runAsync(() async => (await fixture.database.customSelect(
            "SELECT value FROM settings WHERE key LIKE '$pattern' ORDER BY key",
          ).get()).map((row) => row.read<String>('value')).toList()))!;

      Future<void> printStatement() async {
        final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
        final button = find.widgetWithText(
          OutlinedButton,
          tr.text('print_expense_statement'),
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await _finishStatementPrompts(tester);
      }

      Future<List<Object?>> receiptStates() async =>
          (await readScalars('print_dispatch_receipt_v1_%'))
              .map((row) => (jsonDecode(row) as Map)['state']).toList();

      await _pumpExpenses(tester, fixture.store);
      await printStatement();
      expect(observer.calls, 1);
      expect(await receiptStates(), isEmpty);
      final originalId = (await readScalars('print_intent_v1_%')).single;

      observer.accepted = true;
      await tester.tap(find.widgetWithText(SnackBarAction, 'Retry'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2);
      expect(await readScalars('print_intent_v1_%'), [originalId]);
      expect(await receiptStates(), ['accepted']);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(() => open(preserve: true)))!;
      await _pumpExpenses(tester, fixture.store);
      await printStatement();
      expect(observer.calls, 2);
      expect(find.text('Reprint statement?'), findsOneWidget);
      expect(await readScalars('print_intent_v1_%'), [originalId]);

      observer.thrown = StateError('Print outcome unavailable');
      await tester.tap(find.widgetWithText(FilledButton, 'Print another copy'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 3);
      expect(find.text('Print status is uncertain'), findsOneWidget);
      expect(await receiptStates(), unorderedEquals(['accepted', 'unknown']));
      final unknownId = (await readScalars('print_intent_v1_%')).single;
      expect(unknownId, isNot(originalId));
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await printStatement();
      expect(observer.calls, 3);
      expect(find.text('Print status is uncertain'), findsOneWidget);

      observer.thrown = null;
      await tester.tap(find.widgetWithText(FilledButton, 'Print another copy'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 4);
      expect((await readScalars('print_intent_v1_%')).single, isNot(unknownId));
      expect(await receiptStates(), unorderedEquals(['accepted', 'unknown', 'accepted']));
      expect(
        decodeRuntimeAuditPdfText(observer.outputs.last),
        contains('exp010-mounted-replay'),
      );
      expect(fixture.store.commerce.expenses.single.id, 'exp010-mounted-replay');
    },
  );
}
