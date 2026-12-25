import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_shift_report_pdf_service.dart';
import 'package:ventio/models/cash_ledger_transaction.dart';
import 'package:ventio/models/store_profile.dart';

class _ShiftReportPrintObserver extends PrintingPlatform {
  int calls = 0;
  String? name;
  Uint8List? document;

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
    this.name = name;
    document = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only shift report print dispatch is observed.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('closed cash shift report dispatches the requested summary PDF',
      () async {
    final observer = _ShiftReportPrintObserver();
    final previousPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = observer;
    addTearDown(() => PrintingPlatform.instance = previousPlatform);
    final session = CashShiftReportSession(
      id: 'm01-w2-shift-session',
      drawerNo: 'M01-W2-DRAWER-01',
      cashLocationId: 'm01-w2-cash-location',
      cashLocationName: 'M01 W2 Cash Drawer',
      openedAt: DateTime(2025, 4, 1),
      closedAt: DateTime(2025, 4, 30),
      openingBalance: 100,
      expectedCash: 135,
      countedCash: 135,
      difference: 0,
      notes: '',
      openedBy: 'M01 W2 opener',
      closedBy: 'M01 W2 closer',
      branchId: 'm01-w2-branch',
    );
    final movements = <CashLedgerTransaction>[
      CashLedgerTransaction(
        id: 'm01-w2-shift-cash-in',
        type: 'cash_in',
        direction: 'in',
        amount: 50,
        cashLocationId: session.cashLocationId,
        cashDrawerSessionId: session.id,
      ),
      CashLedgerTransaction(
        id: 'm01-w2-shift-cash-out',
        type: 'cash_out',
        direction: 'out',
        amount: 15,
        cashLocationId: session.cashLocationId,
        cashDrawerSessionId: session.id,
      ),
    ];

    await CashShiftReportPdfService.printShift(
      session: session,
      movements: movements,
      detailed: false,
      profile: StoreProfile.defaults.copyWith(name: 'M01 W2 Store'),
      locale: const Locale('en'),
    );

    expect(observer.calls, 1);
    expect(observer.name, 'shift-M01-W2-DRAWER-01');
    expect(observer.document, isNotNull);
    expect(String.fromCharCodes(observer.document!), startsWith('%PDF-'));
    expect(observer.document!.length, greaterThan(1000));
  });

  test('empty cash shift report still dispatches a valid summary PDF',
      () async {
    final observer = _ShiftReportPrintObserver();
    final previousPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = observer;
    addTearDown(() => PrintingPlatform.instance = previousPlatform);
    final session = CashShiftReportSession(
      id: 'm01-w2-empty-shift-session',
      drawerNo: 'M01-W2-EMPTY-01',
      cashLocationId: 'm01-w2-empty-location',
      cashLocationName: 'M01 W2 Empty Drawer',
      openedAt: DateTime(2025, 5, 1),
      closedAt: DateTime(2025, 5, 2),
      openingBalance: 40,
      expectedCash: 40,
      countedCash: 40,
      difference: 0,
      notes: '',
      openedBy: 'M01 W2 opener',
      closedBy: 'M01 W2 closer',
      branchId: 'm01-w2-branch',
    );

    await CashShiftReportPdfService.printShift(
      session: session,
      movements: const <CashLedgerTransaction>[],
      detailed: false,
      profile: StoreProfile.defaults.copyWith(name: 'M01 W2 Store'),
      locale: const Locale('en'),
    );

    expect(observer.calls, 1);
    expect(observer.name, 'shift-M01-W2-EMPTY-01');
    expect(String.fromCharCodes(observer.document!), startsWith('%PDF-'));
    expect(observer.document!.length, greaterThan(1000));
  });
}
