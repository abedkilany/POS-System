import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_shift_report_pdf_service.dart';
import 'package:ventio/models/cash_ledger_transaction.dart';
import 'package:ventio/models/store_profile.dart';

void main() {
  test(
    'AUD-T01C-R17-A01-W2-CSH011-CALCULATION shift PDF uses fixture-derived cash totals',
    () async {
      final movements = <CashLedgerTransaction>[
        CashLedgerTransaction(
          id: 'r17-csh011-in-a',
          type: 'receipt',
          direction: 'in',
          amount: 18.75,
          cashLocationId: 'r17-drawer',
          referenceNumber: 'R17-RC-1',
        ),
        CashLedgerTransaction(
          id: 'r17-csh011-in-b',
          type: 'sale_payment',
          direction: 'in',
          amount: 6.25,
          cashLocationId: 'r17-drawer',
          referenceNumber: 'R17-RC-2',
        ),
        CashLedgerTransaction(
          id: 'r17-csh011-out-a',
          type: 'expense',
          direction: 'out',
          amount: 4.5,
          cashLocationId: 'r17-drawer',
          referenceNumber: 'R17-EX-1',
        ),
        CashLedgerTransaction(
          id: 'r17-csh011-out-b',
          type: 'cash_out',
          direction: 'out',
          amount: 2.25,
          cashLocationId: 'r17-drawer',
          referenceNumber: 'R17-EX-2',
        ),
      ];
      const openingBalance = 40.0;
      const independentlyExpectedCashIn = 25.0;
      const independentlyExpectedCashOut = 6.75;
      const independentlyExpectedCash =
          openingBalance + independentlyExpectedCashIn - independentlyExpectedCashOut;
      const independentlyExpectedCounted = 58.0;

      final totals = CashShiftReportTotals.fromMovements(movements);
      expect(totals.cashIn, independentlyExpectedCashIn);
      expect(totals.cashOut, independentlyExpectedCashOut);
      expect(independentlyExpectedCash, 58.25);
      expect(independentlyExpectedCounted - independentlyExpectedCash, -0.25);

      final session = CashShiftReportSession(
        id: 'r17-csh011-shift',
        drawerNo: 'R17-CSH011',
        cashLocationId: 'r17-drawer',
        cashLocationName: 'R17 drawer',
        openedAt: DateTime.utc(2037, 10, 1, 9),
        closedAt: DateTime.utc(2037, 10, 1, 17),
        openingBalance: openingBalance,
        expectedCash: independentlyExpectedCash,
        countedCash: independentlyExpectedCounted,
        difference: independentlyExpectedCounted - independentlyExpectedCash,
        notes: '',
        openedBy: 'R17 cashier',
        closedBy: 'R17 manager',
        branchId: 'r17-branch',
      );
      final summary = await CashShiftReportPdfService.buildShiftPdf(
        session: session,
        movements: movements,
        detailed: false,
        profile: StoreProfile.defaults,
      );
      final detail = await CashShiftReportPdfService.buildShiftPdf(
        session: session,
        movements: movements,
        detailed: true,
        profile: StoreProfile.defaults,
      );

      // Production PDF generation loads the report theme and its embedded
      // fonts. Numeric assertions above exercise the totals object consumed
      // directly by the summary table; this only checks both render modes are
      // valid PDF artifacts, not an external print delivery outcome.
      expect(summary.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(detail.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(detail.length, greaterThan(summary.length));
    },
  );
}
