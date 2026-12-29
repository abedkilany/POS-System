import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/models/account_transaction.dart';
import 'package:ventio/models/store_profile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CUS-007 customer statement uses fixture-derived amounts and signs',
      () async {
    final from = DateTime.utc(2037, 2, 1);
    final to = DateTime.utc(2037, 2, 28, 23, 59, 59);
    final transactions = <AccountTransaction>[
      AccountTransaction(
        id: 'prior-credit',
        accountType: 'customer',
        accountId: 'customer-7',
        accountName: 'CUS-007 customer',
        date: DateTime.utc(2037, 1, 31, 23, 59, 59),
        type: 'paymentReceived',
        referenceId: 'prior-credit',
        referenceNo: 'CUS-007-PRIOR',
        credit: 40,
      ),
      AccountTransaction(
        id: 'sale-debit',
        accountType: 'customer',
        accountId: 'customer-7',
        accountName: 'CUS-007 customer',
        date: DateTime.utc(2037, 2, 1),
        type: 'saleInvoice',
        referenceId: 'sale-debit',
        referenceNo: 'CUS-007-SALE',
        debit: 100,
      ),
      AccountTransaction(
        id: 'payment-credit',
        accountType: 'customer',
        accountId: 'customer-7',
        accountName: 'CUS-007 customer',
        date: DateTime.utc(2037, 2, 10, 12),
        type: 'paymentReceived',
        referenceId: 'payment-credit',
        referenceNo: 'CUS-007-PAYMENT',
        credit: 20,
      ),
      AccountTransaction(
        id: 'boundary-debit',
        accountType: 'customer',
        accountId: 'customer-7',
        accountName: 'CUS-007 customer',
        date: to,
        type: 'adjustment',
        referenceId: 'boundary-debit',
        referenceNo: 'CUS-007-BOUNDARY',
        debit: 5,
      ),
      AccountTransaction(
        id: 'deleted-debit',
        accountType: 'customer',
        accountId: 'customer-7',
        accountName: 'CUS-007 customer',
        date: DateTime.utc(2037, 2, 12),
        type: 'saleInvoice',
        referenceId: 'deleted-debit',
        referenceNo: 'CUS-007-DELETED',
        debit: 900,
        deletedAt: DateTime.utc(2037, 2, 13),
      ),
      AccountTransaction(
        id: 'future-credit',
        accountType: 'customer',
        accountId: 'customer-7',
        accountName: 'CUS-007 customer',
        date: DateTime.utc(2037, 3, 1),
        type: 'paymentReceived',
        referenceId: 'future-credit',
        referenceNo: 'CUS-007-FUTURE',
        credit: 200,
      ),
    ];

    final calculation = AccountStatementPdfService.calculateAccountStatement(
      transactions: transactions,
      from: from,
      to: to,
    );
    expect(calculation.openingBalance, -40);
    expect(calculation.lines.map((line) => line.reference).toList(),
        <String>['CUS-007-SALE', 'CUS-007-PAYMENT', 'CUS-007-BOUNDARY']);
    expect(calculation.lines.map((line) => line.balance).toList(),
        <double>[60, 40, 45]);
    expect(calculation.lines.map((line) => line.debit).toList(),
        <double>[100, 0, 5]);
    expect(calculation.lines.map((line) => line.credit).toList(),
        <double>[0, 20, 0]);
    expect(calculation.totalDebit, 105);
    expect(calculation.totalCredit, 20);
    expect(calculation.closingBalance, 45);

    const profile = StoreProfile(
      name: 'CUS-007 statement store',
      phone: '',
      address: '',
      currency: 'USD',
      footerNote: '',
    );
    final pdf = await AccountStatementPdfService.buildAccountStatementPdf(
      accountType: 'customer',
      accountName: 'CUS-007 customer',
      transactions: transactions,
      from: from,
      to: to,
      profile: profile,
    );
    final pdfObjects = latin1.decode(pdf, allowInvalid: true);
    expect(pdfObjects.startsWith('%PDF-'), isTrue);
    expect(pdfObjects, contains('/FontFile2'));
  });
}
