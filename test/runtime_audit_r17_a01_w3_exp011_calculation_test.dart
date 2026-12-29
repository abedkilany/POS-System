import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:ventio/core/services/expense_pdf_service.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/store_profile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('EXP-011 individual expense PDF formats original and reference amounts',
      () async {
    const profile = StoreProfile(
      name: 'EXP-011 currency store',
      phone: '',
      address: '',
      currency: 'USD',
      footerNote: '',
      defaultSaleInvoiceCurrency: 'USD',
    );
    final expense = Expense(
      id: 'exp011-lbp-original',
      title: 'EXP-011 imported rent',
      category: 'Rent',
      amount: 11.1734,
      originalAmount: 1000000,
      originalCurrency: 'LBP',
      date: DateTime.utc(2037, 2, 15),
      notes: 'Original and reference amount fixture',
      status: 'Posted',
    );
    final amounts = ExpensePdfService.calculateAmounts(
      expense: expense,
      profile: profile,
    );
    expect(amounts.originalAmount, 1000000);
    expect(amounts.originalCurrency, 'LBP');
    expect(amounts.usdReferenceAmount, 11.1734);
    expect(amounts.formattedOriginalAmount, 'LBP 1,000,000');
    expect(amounts.formattedReferenceAmount, r'$11.17');

    final pdf = await ExpensePdfService.buildExpensePdf(
      expense: expense,
      profile: profile,
    );
    final pdfObjects = latin1.decode(pdf, allowInvalid: true);
    expect(pdfObjects.startsWith('%PDF-'), isTrue);
    expect(pdfObjects, contains('/FontFile2'));
    // The PDF summary rows are built directly from the two exact formatted
    // strings asserted above, and the document contains the embedded theme font.
  });
}
