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
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/print_settings.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _ExpensePrintResponse {
  const _ExpensePrintResponse.accepted()
      : accepted = true,
        throws = false;
  const _ExpensePrintResponse.rejected()
      : accepted = false,
        throws = false;
  const _ExpensePrintResponse.unknown()
      : accepted = false,
        throws = true;

  final bool accepted;
  final bool throws;
}

class _ControlledExpensePrinter extends PrintingPlatform {
  final responses = <_ExpensePrintResponse>[];
  final outputs = <Uint8List>[];
  int calls = 0;
  Completer<void>? entered;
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
    calls++;
    if (entered?.isCompleted == false) entered!.complete();
    final held = barrier;
    if (held != null) await held.future;
    final response = responses.removeAt(0);
    if (response.throws) throw StateError('expense outcome unknown');
    if (response.accepted) outputs.add(await onLayout(format));
    return response.accepted;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only individual expense print is observed.');
}

const _profile = StoreProfile(
  name: 'EXP-011 retry store',
  phone: '',
  address: '',
  currency: 'USD',
  footerNote: '',
);

final _expenseFixture = Expense(
  id: 'exp011-retry-expense',
  title: 'EXP-011 retry expense',
  category: 'Rent',
  amount: 19.95,
  date: DateTime.utc(2037, 2, 15),
  notes: 'Retry fixture',
  status: 'Posted',
);

Future<PrintDispatchOutcome> _intent(String requestId) =>
    ExpensePdfService.printExpenseWithIntent(
      requestId: requestId,
      expense: _expenseFixture,
      profile: _profile,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('EXP-011 same intent suppresses replay and controls retry', () async {
    final printer = _ControlledExpensePrinter()
      ..responses.add(const _ExpensePrintResponse.accepted())
      ..responses.add(const _ExpensePrintResponse.rejected())
      ..responses.add(const _ExpensePrintResponse.accepted())
      ..entered = Completer<void>()
      ..barrier = Completer<void>();
    final previous = PrintingPlatform.instance;
    PrintingPlatform.instance = printer;
    addTearDown(() => PrintingPlatform.instance = previous);

    final first = _intent('exp011-accepted-replay');
    await printer.entered!.future;
    final overlap = _intent('exp011-accepted-replay');
    expect(printer.calls, 1);
    printer.barrier!.complete();
    expect(await first, PrintDispatchOutcome.accepted);
    expect(await overlap, PrintDispatchOutcome.accepted);
    expect(await _intent('exp011-accepted-replay'),
        PrintDispatchOutcome.accepted);
    expect(printer.calls, 1);
    expect(printer.outputs, hasLength(1));

    expect(await _intent('exp011-definite-retry'),
        PrintDispatchOutcome.rejected);
    expect(await _intent('exp011-definite-retry'),
        PrintDispatchOutcome.accepted);
    expect(printer.calls, 3);
    expect(printer.outputs, hasLength(2));
  });

  test('EXP-011 unknown replay suppresses same ID and permits fresh ID',
      () async {
    final printer = _ControlledExpensePrinter()
      ..responses.add(const _ExpensePrintResponse.unknown())
      ..responses.add(const _ExpensePrintResponse.accepted());
    final previous = PrintingPlatform.instance;
    PrintingPlatform.instance = printer;
    addTearDown(() => PrintingPlatform.instance = previous);

    expect(await _intent('exp011-unknown'), PrintDispatchOutcome.unknown);
    expect(await _intent('exp011-unknown'), PrintDispatchOutcome.unknown);
    expect(printer.calls, 1);
    expect(await _intent('exp011-fresh-intent'),
        PrintDispatchOutcome.accepted);
    expect(printer.calls, 2);
    expect(printer.outputs, hasLength(1));
  });

  test('EXP-011 pre-dispatch build failure does not call print transport',
      () async {
    final printer = _ControlledExpensePrinter();
    final previous = PrintingPlatform.instance;
    PrintingPlatform.instance = printer;
    addTearDown(() => PrintingPlatform.instance = previous);

    await expectLater(
      PrintService.printPdfWithOutcome(
        context: null,
        profile: _profile,
        documentKey: PrintDocumentKeys.expense,
        bytesBuilder: (_) async => throw StateError('fixture build failure'),
        name: 'EXP-011-pre-dispatch-failure',
        defaultFormat: PdfPageFormat.a4,
      ),
      throwsA(isA<StateError>()),
    );
    expect(printer.calls, 0);
  });

  testWidgets('EXP-011 store guard and unknown confirmation gate extra print',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = (await tester.runAsync(() async {
      final ready = await support.readyPhase5SqliteStore();
      await ready.commerce.addOrUpdateExpense(Expense(
        id: 'r17-exp011-retry',
        title: 'R17 EXP-011 retry expense',
        category: 'Rent',
        amount: 19.95,
        date: DateTime.utc(2037, 2, 15),
        notes: 'Retry fixture',
      ));
      await ready.commerce.postExpense('r17-exp011-retry', paidInCash: false);
      return ready;
    }))!;
    final expense = store.commerce.expenses.singleWhere(
      (item) => item.id == 'r17-exp011-retry',
    );
    final printer = _ControlledExpensePrinter()
      ..responses.add(const _ExpensePrintResponse.accepted())
      ..responses.add(const _ExpensePrintResponse.unknown())
      ..responses.add(const _ExpensePrintResponse.accepted())
      ..entered = Completer<void>()
      ..barrier = Completer<void>();
    final previous = PrintingPlatform.instance;
    PrintingPlatform.instance = printer;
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
            child: const Text('Print EXP-011 expense'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final printAction = find.text('Print EXP-011 expense');
    await tester.tap(printAction);
    await printer.entered!.future;
    expect(printer.calls, 1);
    await tester.tap(printAction);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(printer.calls, 1);

    printer.barrier!.complete();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(printer.outputs, hasLength(1));
    await tester.tap(printAction);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Print status is uncertain'), findsOneWidget);
    expect(printer.calls, 2);
    await tester.tap(find.text('Print another copy'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(printer.calls, 3);
    expect(printer.outputs, hasLength(2));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
