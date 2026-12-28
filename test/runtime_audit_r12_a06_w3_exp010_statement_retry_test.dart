import 'dart:async';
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
import 'package:ventio/features/accounts/account_statement_actions.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _R12ExpenseStatementPrintObserver extends PrintingPlatform {
  int calls = 0;
  final outputs = <Uint8List>[];
  Completer<void>? barrier;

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
    final held = barrier;
    if (held != null) await held.future;
    outputs.add(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only expense statement dispatch is observed.');
}

Future<void> _completeExpenseStatementPrompts(WidgetTester tester) async {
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
    'EXP-010 expense statement drops overlapping request and permits explicit reprint',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'r12-exp010-rent',
          title: 'R12 statement rent',
          category: 'Rent',
          amount: 19.95,
          date: DateTime.now(),
          notes: 'R12 expense statement fixture',
        ));
        await ready.commerce.postExpense(
          'r12-exp010-rent',
          paidInCash: false,
        );
        return ready;
      }))!;

      final observer = _R12ExpenseStatementPrintObserver()
        ..barrier = Completer<void>();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => printExpenseStatementForPeriod(
                context: context,
                store: store,
              ),
              child: const Text('Print expense statement'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final printAction = find.text('Print expense statement');

      await tester.tap(printAction);
      await _completeExpenseStatementPrompts(tester);
      expect(observer.calls, 1);

      await tester.tap(printAction);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      expect(find.text('Done'), findsNothing);
      expect(find.text('Expense account filter'), findsNothing);

      observer.barrier!.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);

      await tester.tap(printAction);
      await _completeExpenseStatementPrompts(tester);
      expect(observer.calls, 2);
      expect(observer.outputs, hasLength(2));
      expect(observer.outputs.every((bytes) =>
          String.fromCharCodes(bytes.take(5)) == '%PDF-'), isTrue);

      final expense = store.commerce.expenses.singleWhere(
        (item) => item.id == 'r12-exp010-rent',
      );
      expect(expense.status, 'Posted');
      expect(expense.amount, 19.95);
    },
  );
}
