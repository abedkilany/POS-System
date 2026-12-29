import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/store_profile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('EXP-010 expense statement applies date, status, sign and rounding rules',
      () async {
    final from = DateTime.utc(2037, 2, 1);
    final to = DateTime.utc(2037, 2, 28, 23, 59, 59, 999, 999);
    final expenses = <Expense>[
      Expense(
        id: 'prior-posted',
        title: 'Prior period',
        category: 'Rent',
        amount: 33,
        date: DateTime.utc(2037, 1, 31, 23, 59, 59),
        notes: '',
        status: 'Posted',
      ),
      Expense(
        id: 'z-posted',
        title: 'Posted movement',
        category: 'Rent',
        amount: 15.126,
        date: DateTime.utc(2037, 2, 1, 9),
        notes: '',
        status: 'Posted',
      ),
      Expense(
        id: 'a-cancelled',
        title: 'Cancelled movement',
        category: 'Rent',
        amount: 3.256,
        date: DateTime.utc(2037, 2, 1, 9),
        notes: '',
        status: 'Cancelled',
      ),
      Expense(
        id: 'm-boundary',
        title: 'Inclusive end boundary',
        category: 'Utilities',
        amount: 4.004,
        date: to,
        notes: '',
        status: 'Posted',
      ),
      Expense(
        id: 'after-boundary',
        title: 'Just after end boundary',
        category: 'Utilities',
        amount: 1000,
        date: to.add(const Duration(microseconds: 1)),
        notes: '',
        status: 'Posted',
      ),
      Expense(
        id: 'draft-in-range',
        title: 'Draft movement',
        category: 'Rent',
        amount: 200,
        date: DateTime.utc(2037, 2, 15),
        notes: '',
        status: 'Draft',
      ),
      Expense(
        id: 'deleted-in-range',
        title: 'Deleted movement',
        category: 'Rent',
        amount: 400,
        date: DateTime.utc(2037, 2, 16),
        notes: '',
        status: 'Posted',
        deletedAt: DateTime.utc(2037, 2, 17),
      ),
    ];
    final calculation = AccountStatementPdfService.calculateExpenseStatement(
      expenses: expenses,
      from: from,
      to: to,
    );
    expect(
      calculation.lines.map((line) => line.reference).toList(),
      <String>['a-cancelled', 'z-posted', 'm-boundary'],
    );
    expect(calculation.lines.map((line) => line.debit).toList(),
        <double>[0, 15.126, 4.004]);
    expect(calculation.lines.map((line) => line.credit).toList(),
        <double>[3.256, 0, 0]);
    final balances = calculation.lines.map((line) => line.balance).toList();
    expect(balances[0], closeTo(-3.256, 0.0000001));
    expect(balances[1], closeTo(11.87, 0.0000001));
    expect(balances[2], closeTo(15.874, 0.0000001));
    expect(calculation.totalDebit, closeTo(19.13, 0.0000001));
    expect(calculation.totalCredit, closeTo(3.256, 0.0000001));
    expect(calculation.closingBalance, closeTo(15.874, 0.0000001));

    const profile = StoreProfile(
      name: 'EXP-010 statement store',
      phone: '',
      address: '',
      currency: 'USD',
      footerNote: '',
    );
    expect(formatUsdReferenceAmount(calculation.totalDebit, profile), r'$19.13');
    expect(formatUsdReferenceAmount(calculation.totalCredit, profile), r'$3.26');
    expect(
        formatUsdReferenceAmount(calculation.closingBalance, profile), r'$15.87');

    final pdf = await AccountStatementPdfService.buildExpenseStatementPdf(
      expenses: expenses,
      from: from,
      to: to,
      profile: profile,
      accountName: 'EXP-010 fixture expenses',
    );
    final pdfObjects = latin1.decode(pdf, allowInvalid: true);
    expect(pdfObjects.startsWith('%PDF-'), isTrue);
    expect(pdfObjects, contains('/FontFile2'));
  });
}
