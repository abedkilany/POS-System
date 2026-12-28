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
import 'package:ventio/core/services/expense_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _R12ExpensePrintObserver extends PrintingPlatform {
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
      throw UnsupportedError('Only individual expense dispatch is observed.');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'EXP-011 single expense suppresses overlapping print and allows explicit reprint',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'r12-exp011-rent',
          title: 'R12 individual expense',
          category: 'Rent',
          amount: 19.95,
          date: DateTime.now(),
          notes: 'R12 individual expense fixture',
        ));
        await ready.commerce.postExpense(
          'r12-exp011-rent',
          paidInCash: false,
        );
        return ready;
      }))!;
      final expense = store.commerce.expenses.singleWhere(
        (item) => item.id == 'r12-exp011-rent',
      );

      final observer = _R12ExpensePrintObserver()..barrier = Completer<void>();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => ExpensePdfService.printExpense(
                context: context,
                expense: expense,
                profile: store.runtime.profile,
                locale: Localizations.localeOf(context),
              ),
              child: const Text('Print individual expense'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final printAction = find.text('Print individual expense');

      await tester.tap(printAction);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 1);

      await tester.tap(printAction);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 1);

      observer.barrier!.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);

      await tester.tap(printAction);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2);
      expect(observer.outputs, hasLength(2));
      expect(observer.outputs.every((bytes) =>
          String.fromCharCodes(bytes.take(5)) == '%PDF-'), isTrue);

      final durable = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect('''
            SELECT COUNT(*) AS row_count, amount, expense_status
            FROM expenses
            WHERE id = 'r12-exp011-rent' AND deleted_at = ''
          ''').getSingle());
      expect(durable!.read<int>('row_count'), 1);
      expect(durable.read<double>('amount'), 19.95);
      expect(durable.read<String>('expense_status'), 'Posted');
    },
  );
}
