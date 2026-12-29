import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/cash_receipt_pdf_service.dart';
import 'package:ventio/models/cash_ledger_transaction.dart';
import 'package:ventio/models/store_profile.dart';

void main() {
  test(
    'AUD-T01C-R17-A01-W2-CSH012-CALCULATION receipt PDF uses persisted amount currency and direction',
    () async {
      final transaction = CashLedgerTransaction(
        id: 'r17-csh012-transaction',
        type: 'receipt',
        direction: 'in',
        amount: 37.5,
        currency: 'EUR',
        cashLocationId: 'r17-drawer',
        referenceType: 'receipt_voucher',
        referenceId: 'r17-voucher-id',
        referenceNumber: 'R17-RC-104',
        partyType: 'customer',
        partyId: 'r17-customer',
        partyName: 'R17 customer',
        createdBy: 'R17 cashier',
        notes: 'fixture receipt',
      );

      final fields = CashReceiptPdfFields.fromTransaction(transaction);
      expect(fields.amountText, '37.50 EUR');
      expect(fields.reference, 'R17-RC-104 • r17-voucher-id');
      expect(fields.isCashIn, isTrue);

      final pdf = await CashReceiptPdfService.buildReceiptPdf(
        transaction: transaction,
        profile: StoreProfile.defaults,
      );
      // The production renderer loads the embedded font set. These checks
      // establish artifact generation only; no text extraction or printer
      // delivery outcome is asserted.
      expect(pdf.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(pdf.length, greaterThan(500));
    },
  );
}
