import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_receipt_pdf_service.dart';
import 'package:ventio/core/services/cash_shift_report_pdf_service.dart';
import 'package:ventio/models/cash_ledger_transaction.dart';
import 'package:ventio/models/store_profile.dart';

String _source(String path) => File(path).readAsStringSync();

void _expectPdfArtifact(List<int> bytes) {
  expect(bytes.take(4).toList(), <int>[37, 80, 68, 70]);
  expect(bytes.length, greaterThan(500));
}

void main() {
  test('CSH-011 shift report caller passes the selected session and movements', () {
    final source = _source('lib/features/cash/cash_page_methods_04.dart');
    for (final contract in <String>[
      '_loadAllShiftMovements',
      'CashShiftReportPdfService.printShift(',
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
    final summary = await CashShiftReportPdfService.buildShiftPdf(
      session: session, movements: movements, detailed: false,
      profile: StoreProfile.defaults,
    );
    final detail = await CashShiftReportPdfService.buildShiftPdf(
      session: session, movements: movements, detailed: true,
      profile: StoreProfile.defaults,
    );
    _expectPdfArtifact(summary);
    _expectPdfArtifact(detail);
    expect(detail.length, greaterThan(summary.length));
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
    final transaction = CashLedgerTransaction(
      id: 'receipt-1', type: 'receipt', direction: 'in', amount: 37.5,
      currency: 'EUR', cashLocationId: 'drawer', referenceType: 'receipt_voucher',
      referenceId: 'voucher-id', referenceNumber: 'CSH-012-RC',
      partyType: 'customer', partyId: 'customer-1', partyName: 'Customer',
    );
    final fields = CashReceiptPdfFields.fromTransaction(transaction);
    expect(fields.amountText, '37.50 EUR');
    expect(fields.reference, 'CSH-012-RC • voucher-id');
    expect(fields.isCashIn, isTrue);
    final pdf = await CashReceiptPdfService.buildReceiptPdf(
      transaction: transaction, profile: StoreProfile.defaults,
    );
    _expectPdfArtifact(pdf);
  });

  test('CSH-012 retry boundaries surface unknown outcomes and require a fresh user intent', () {
    final source = _source('lib/features/cash/cash_history_panel.dart');
    expect(source, contains('Print outcome is still unknown. Check the printer'));
    expect(source, contains('_confirmAmbiguousReceiptRetry('));
    expect(source, contains('if (retry && dialogContext.mounted)'));
    // Durable accepted-intent receipts are owned by the shared print service
    // handoff. This witness deliberately makes no physical exactly-once claim.
  });
}
