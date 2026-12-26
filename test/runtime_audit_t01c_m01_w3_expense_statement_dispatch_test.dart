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
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _ExpenseStatementPrintObserver extends PrintingPlatform {
  final names = <String>[];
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
    names.add(name);
    outputs.add(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only expense statement print dispatch is observed.');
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

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W3-EXP010-CROSS: expense statement routes persisted expenses to the print consumer',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'm01-w3-exp010-statement-expense',
          title: 'M01 W3 statement fixture',
          category: 'Office',
          amount: 18.25,
          originalAmount: 18.25,
          originalCurrency: 'USD',
          date: DateTime.now(),
          notes: 'expense statement source record',
          status: 'Draft',
        ));
        await ready.commerce.postExpense(
          'm01-w3-exp010-statement-expense',
          paidInCash: false,
        );
        return ready;
      }))!;
      final database = SqliteMigrationManager.database!;
      final persistedExpense = await tester.runAsync(() => database.customSelect(
            'SELECT amount, title, status FROM expenses WHERE id = ?',
            variables: const <Variable<Object>>[
              Variable<String>('m01-w3-exp010-statement-expense'),
            ],
          ).getSingle());
      expect(persistedExpense!.read<double>('amount'), 18.25);
      expect(persistedExpense.read<String>('status'), 'Posted');

      final observer = _ExpenseStatementPrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.text(tr.text('print_expense_statement')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final datePicker = find.byType(DateRangePickerDialog);
      expect(datePicker, findsOneWidget);
      final now = DateTime.now();
      Navigator.of(tester.element(datePicker)).pop(DateTimeRange(
        start: DateTime(now.year, now.month, 1),
        end: DateTime(now.year, now.month, now.day),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Expense account filter'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(observer.names, <String>['expense-statement']);
      expect(observer.outputs, hasLength(1));
      expect(String.fromCharCodes(observer.outputs.single), startsWith('%PDF-'));
      expect(observer.outputs.single.length, greaterThan(400));
      expect(tester.takeException(), isNull);
    },
  );
}
