import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/services/cash_receipt_pdf_service.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/core/services/cash_shift_report_pdf_service.dart';
import 'package:ventio/features/cash/cash_history_panel.dart';
import 'package:ventio/models/cash_ledger_transaction.dart';
import 'package:ventio/models/store_profile.dart';

import 'helpers/runtime_audit_pdf_text.dart';
import 'helpers/runtime_audit_print_observer.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

String _source(String path) => File(path).readAsStringSync();

void _expectPdfArtifact(List<int> bytes) {
  expect(bytes.take(4).toList(), <int>[37, 80, 68, 70]);
  expect(bytes.length, greaterThan(500));
}

class _ReceiptDispatchObserver extends RuntimeAuditPrintObserver {
  int calls = 0;
  bool reject = false;
  bool loseResponse = false;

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
    if (reject) return false;
    await super.layoutPdf(
      printer,
      onLayout,
      name,
      format,
      dynamicLayout,
      usePrinterSettings,
      outputType,
      forceCustomPrintPaper,
      windowsModernDialog,
    );
    if (loseResponse) throw StateError('Receipt dispatch response was lost');
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CSH-011 shift report caller passes the selected session and movements', () {
    final source = _source('lib/features/cash/cash_page_methods_04.dart');
    for (final contract in <String>[
      '_loadAllShiftMovements',
      'CashShiftReportPdfService',
      '.printShift(',
      'session: session,',
      'movements: movements,',
      'detailed: printDetailed,',
      'profile: widget.store.runtime.profile,',
    ]) {
      expect(source, contains(contract));
    }
  });

  test('CSH-011 report amounts match independent shift movement totals', () async {
    final movements = <CashLedgerTransaction>[
      CashLedgerTransaction(id: 'cash-in-1', type: 'receipt', direction: 'in', amount: 18.75, cashLocationId: 'drawer'),
      CashLedgerTransaction(id: 'cash-in-2', type: 'sale_payment', direction: 'in', amount: 6.25, cashLocationId: 'drawer'),
      CashLedgerTransaction(id: 'cash-out-1', type: 'expense', direction: 'out', amount: 4.5, cashLocationId: 'drawer'),
      CashLedgerTransaction(id: 'cash-out-2', type: 'cash_out', direction: 'out', amount: 2.25, cashLocationId: 'drawer'),
    ];
    const independentlyExpectedIn = 25.0;
    const independentlyExpectedOut = 6.75;
    const opening = 40.0;
    const independentlyExpected = opening + independentlyExpectedIn - independentlyExpectedOut;
    const counted = 58.0;
    final totals = CashShiftReportTotals.fromMovements(movements);
    expect(totals.cashIn, independentlyExpectedIn);
    expect(totals.cashOut, independentlyExpectedOut);
    expect(independentlyExpected, 58.25);
    expect(counted - independentlyExpected, -0.25);

    final session = CashShiftReportSession(
      id: 'shift-1', drawerNo: 'CSH-011', cashLocationId: 'drawer',
      cashLocationName: 'Main drawer', openedAt: DateTime.utc(2037, 10, 1, 9),
      closedAt: DateTime.utc(2037, 10, 1, 17), openingBalance: opening,
      expectedCash: independentlyExpected, countedCash: counted,
      difference: counted - independentlyExpected, notes: '', openedBy: 'cashier',
      closedBy: 'manager', branchId: 'main',
    );
    final observer = RuntimeAuditPrintObserver();
    final previousPrinter = PrintingPlatform.instance;
    PrintingPlatform.instance = observer;
    addTearDown(() => PrintingPlatform.instance = previousPrinter);
    for (final detailed in [false, true]) {
      await CashShiftReportPdfService.printShift(
        session: session,
        movements: movements,
        detailed: detailed,
        profile: StoreProfile.defaults,
      );
    }
    expect(observer.outputs, hasLength(2));
    for (final bytes in observer.outputs) {
      _expectPdfArtifact(bytes);
      final text = decodeRuntimeAuditPdfText(bytes);
      for (final amount in ['40.00', '25.00', '6.75', '58.25', '58.00', '-0.25']) {
        expect(text.split(RegExp(r'\s+')), contains(amount));
      }
      expect(text, contains('CSH-011'));
    }
    final detail = decodeRuntimeAuditPdfText(observer.outputs.last);
    for (final amount in ['18.75', '6.25', '4.50', '2.25']) {
      expect(detail.split(RegExp(r'\s+')), contains(amount));
    }
  });

  test('CSH-012 receipt route uses the selected persisted transaction', () {
    final source = _source('lib/features/cash/cash_history_panel.dart');
    for (final contract in <String>[
      'CashReceiptPdfService.printReceipt(',
      'transaction: item,',
      'profile: widget.store.runtime.profile,',
      'locale: Localizations.localeOf(context),',
      "_l(tr, 'Print receipt', 'طباعة الإيصال')",
    ]) {
      expect(source, contains(contract));
    }
  });

  test('CSH-012 receipt fields preserve persisted amount, currency, direction and reference', () async {
    final fixture = await M03Fixture.open();
    await fixture.database.customStatement(
      "INSERT INTO cash_ledger_transactions "
      "(id, type, direction, amount, currency, cash_location_id, "
      "reference_type, reference_id, reference_number, party_name, occurred_at, created_at, updated_at) "
      "VALUES ('receipt-1', 'receipt', 'in', 37.5, 'EUR', 'drawer', "
      "'receipt_voucher', 'voucher-id', 'CSH-012-RC', 'Audit receipt customer', ?, ?, ?)",
      <Object?>['2037-10-01T09:00:00Z', '2037-10-01T09:00:00Z', '2037-10-01T09:00:00Z'],
    );
    final transaction = (await CashLedgerService(fixture.database).findById('receipt-1'))!;
    final observer = RuntimeAuditPrintObserver();
    final previousPrinter = PrintingPlatform.instance;
    PrintingPlatform.instance = observer;
    addTearDown(() => PrintingPlatform.instance = previousPrinter);

    expect(
      await CashReceiptPdfService.printReceipt(
        transaction: transaction,
        profile: StoreProfile.defaults,
      ),
      PrintDispatchOutcome.accepted,
    );
    final bytes = observer.outputs.single;
    _expectPdfArtifact(bytes);
    final text = decodeRuntimeAuditPdfText(bytes).replaceAll(RegExp(r'\s+'), ' ');
    expect(text, contains('37.50 EUR'));
    expect(text, contains('CSH-012-RC'));
    expect(text, contains('voucher-id'));
    expect(text, contains('Audit receipt customer'));
    expect(text, contains(RegExp(r'\bDirection\s+In\b')));

  });

  testWidgets(
    'CSH-012 mounted receipt retries rejection, retains acceptance on reopen, and confirms fresh reprint',
    (tester) async {
      m03UseWideView(tester);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-csh012-'),
      ))!;
      final file = File('${directory.path}/cash.sqlite');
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
      await tester.runAsync(() => fixture.database.customStatement(
        "INSERT INTO cash_ledger_transactions "
        "(id, type, direction, amount, currency, cash_location_id, "
        "cash_drawer_session_id, reference_type, reference_id, reference_number, "
        "occurred_at, created_at, updated_at) "
        "VALUES ('cash-print-1', 'receipt', 'in', 37.5, 'EUR', 'drawer', "
        "'shift-1', 'receipt_voucher', 'voucher-id', 'CSH-012-REPLAY', ?, ?, ?)",
        <Object?>['2037-10-01T09:00:00Z', '2037-10-01T09:00:00Z', '2037-10-01T09:00:00Z'],
      ));

      Future<List<String>> rows(String pattern) async =>
          (await tester.runAsync(() async => (await fixture.database.customSelect(
            "SELECT value FROM settings WHERE key LIKE '$pattern' ORDER BY key",
          ).get()).map((row) => row.read<String>('value')).toList()))!;
      Future<String> currentRequest() async =>
          (await rows('print_intent_v1_%')).single;
      Future<List<Object?>> outcomes() async => (await rows('print_dispatch_receipt_v1_%'))
          .map((row) => (jsonDecode(row) as Map)['state'])
          .toList();

      final printObserver = _ReceiptDispatchObserver()..reject = true;
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = printObserver;
      addTearDown(() => PrintingPlatform.instance = previous);

      Future<void> openReceipt() async {
        await tester.pumpWidget(m03App(Scaffold(body: CashHistoryPanel(
          store: fixture.store,
          cashLocationId: 'drawer',
          currentSessionId: 'shift-1',
          refreshKey: 0,
        ))));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.tap(find.textContaining('CSH-012-REPLAY'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await openReceipt();
      final print = find.widgetWithText(TextButton, 'Print receipt');
      await tester.tap(print);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final originalRequest = await currentRequest();
      expect(printObserver.calls, 1);
      expect(printObserver.outputs, isEmpty);
      expect(await outcomes(), isEmpty);

      printObserver.reject = false;
      await tester.tap(print);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(printObserver.calls, 2);
      expect(await currentRequest(), originalRequest);
      expect(await outcomes(), ['accepted']);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(() => open(preserve: true)))!;
      await openReceipt();
      await tester.tap(print);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Reprint receipt?'), findsOneWidget);
      expect(printObserver.calls, 2);
      expect(await currentRequest(), originalRequest);
      expect(await outcomes(), ['accepted']);
      printObserver.loseResponse = true;
      await tester.tap(find.widgetWithText(FilledButton, 'Reprint'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(printObserver.calls, 3);
      expect(find.text('Print status unknown'), findsOneWidget);
      final uncertainRequest = await currentRequest();
      expect(uncertainRequest, isNot(originalRequest));
      expect(await outcomes(), unorderedEquals(['accepted', 'unknown']));

      await tester.tap(find.widgetWithText(TextButton, 'Keep receipt'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(print);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(printObserver.calls, 3);
      expect(await currentRequest(), uncertainRequest);
      printObserver.loseResponse = false;
      await tester.tap(find.widgetWithText(FilledButton, 'Print again'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(printObserver.calls, 4);
      expect(await currentRequest(), isNot(uncertainRequest));
      expect(await outcomes(), unorderedEquals(['accepted', 'unknown', 'accepted']));
      expect(printObserver.outputs, hasLength(3));
      final paymentRows = (await tester.runAsync(() => fixture.database.customSelect(
        "SELECT amount, currency FROM cash_ledger_transactions WHERE id = 'cash-print-1'",
      ).get()))!;
      expect(paymentRows, hasLength(1));
      expect(paymentRows.single.read<double>('amount'), 37.5);
      expect(paymentRows.single.read<String>('currency'), 'EUR');
    },
  );
}
