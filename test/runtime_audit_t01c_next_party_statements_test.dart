import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/core/services/customer_receivables_pdf_service.dart';
import 'package:ventio/models/account_transaction.dart';
import 'package:ventio/models/store_profile.dart';

String _source(String path) => File(path).readAsStringSync();
void _expectPdfArtifact(List<int> bytes) {
  expect(bytes.take(4).toList(), <int>[37, 80, 68, 70]);
  expect(bytes.length, greaterThan(500));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CUS-007 customer caller uses the account statement dispatch route', () {
    final source = _source('lib/features/accounts/account_statement_actions.dart');
    expect(source, contains('printAccountStatementForAccount('));
    expect(source, contains('AccountStatementPdfService.printAccountStatement('));
    expect(source, contains('store.accounting.transactionsForAccount('));
    expect(source, contains('final from = _startOfDay(range.start)'));
    expect(source, contains('final to = _endOfDay(range.end)'));
  });

  test('CUS-007 statement rows and balances respect cutoff and stored ledger signs', () async {
    final from = DateTime.utc(2037, 2, 1);
    final to = DateTime.utc(2037, 2, 28, 23, 59, 59);
    const accountName = 'CUS-007 customer';
    final rows = <AccountTransaction>[
      AccountTransaction(id: 'prior', accountType: 'customer', accountId: 'c7', accountName: accountName, date: DateTime.utc(2037, 1, 31, 23, 59, 59), type: 'paymentReceived', referenceId: 'prior', referenceNo: 'CUS-007-PRIOR', credit: 40),
      AccountTransaction(id: 'sale', accountType: 'customer', accountId: 'c7', accountName: accountName, date: from, type: 'saleInvoice', referenceId: 'sale', referenceNo: 'CUS-007-SALE', debit: 100),
      AccountTransaction(id: 'payment', accountType: 'customer', accountId: 'c7', accountName: accountName, date: DateTime.utc(2037, 2, 10, 12), type: 'paymentReceived', referenceId: 'payment', referenceNo: 'CUS-007-PAYMENT', credit: 20),
      AccountTransaction(id: 'end', accountType: 'customer', accountId: 'c7', accountName: accountName, date: to, type: 'adjustment', referenceId: 'end', referenceNo: 'CUS-007-END', debit: 5),
      AccountTransaction(id: 'deleted', accountType: 'customer', accountId: 'c7', accountName: accountName, date: DateTime.utc(2037, 2, 12), type: 'saleInvoice', referenceId: 'deleted', referenceNo: 'CUS-007-DELETED', debit: 900, deletedAt: DateTime.utc(2037, 2, 13)),
      AccountTransaction(id: 'future', accountType: 'customer', accountId: 'c7', accountName: accountName, date: DateTime.utc(2037, 3, 1), type: 'paymentReceived', referenceId: 'future', referenceNo: 'CUS-007-FUTURE', credit: 200),
    ];
    final calc = AccountStatementPdfService.calculateAccountStatement(transactions: rows, from: from, to: to);
    expect(calc.openingBalance, -40);
    expect(calc.lines.map((line) => line.reference).toList(), <String>['CUS-007-SALE', 'CUS-007-PAYMENT', 'CUS-007-END']);
    expect(calc.lines.map((line) => line.balance).toList(), <double>[60, 40, 45]);
    expect(calc.totalDebit, 105);
    expect(calc.totalCredit, 20);
    expect(calc.closingBalance, 45);
    final pdf = await AccountStatementPdfService.buildAccountStatementPdf(
      accountType: 'customer', accountName: accountName, transactions: rows,
      from: from, to: to, profile: StoreProfile.defaults,
    );
    _expectPdfArtifact(pdf);
  });

  test('CUS-008 actual CustomersPage route filters and totals unpaid customers', () async {
    final caller = _source('lib/features/customers/customers_page.dart');
    expect(caller, contains('CustomerReceivablesPdfService.print('));
    expect(caller, contains('CustomerReceivablesReport.fromRows('));
    expect(caller, contains('CommerceDefaults.walkInCustomerId'));
    expect(caller, contains("accountBalance('customer', customer.id)"));
    final report = CustomerReceivablesReport.fromRows(const <CustomerReceivableRow>[
      CustomerReceivableRow(name: 'Small', phone: '555-1', balance: 30.25),
      CustomerReceivableRow(name: 'Largest', phone: '555-2', balance: 75.5),
      CustomerReceivableRow(name: 'Settled', phone: '555-3', balance: 0),
      CustomerReceivableRow(name: 'Overpaid', phone: '555-4', balance: -12),
      CustomerReceivableRow(name: 'Below threshold', phone: '555-5', balance: 0.0001),
    ]);
    expect(report.customers.map((row) => row.name).toList(), <String>['Largest', 'Small']);
    expect(report.customers.map((row) => row.balance).toList(), <double>[75.5, 30.25]);
    expect(report.total, 105.75);
    final pdf = await CustomerReceivablesPdfService.build(
      report: report, profile: StoreProfile.defaults, locale: const Locale('en'),
    );
    _expectPdfArtifact(pdf);
  });

  test('CUS-007 and CUS-008 replay callers preserve uncertainty and deliberate fresh intent boundaries', () {
    final account = _source('lib/features/accounts/account_statement_actions.dart');
    expect(account, contains('Print status is uncertain'));
    expect(account, contains('PrintIntentReceiptService.isAccepted('));
    expect(account, contains('if (confirmed != true || !context.mounted) return;'));
    final receivables = _source('lib/features/customers/customers_page.dart');
    expect(receivables, contains('Print status unknown'));
    expect(receivables, contains('_confirmReceivablesPrint('));
    // Durable accepted-intent receipts remain subject to the shared PrintService owner handoff.
  });

  test('SUP-006 supplier statement calculation uses the actual account PDF builder', () async {
    final from = DateTime.utc(2038, 2, 1);
    final to = DateTime.utc(2038, 2, 28, 23, 59, 59, 999);
    final rows = <AccountTransaction>[
      AccountTransaction(id: 'prior', accountType: 'supplier', accountId: 's6', accountName: 'SUP-006 supplier', date: DateTime.utc(2038, 1, 31, 23, 59, 59), type: 'purchaseInvoice', referenceId: 'prior', referenceNo: 'SUP-006-PRIOR', credit: 52.5),
      AccountTransaction(id: 'invoice', accountType: 'supplier', accountId: 's6', accountName: 'SUP-006 supplier', date: from, type: 'purchaseInvoice', referenceId: 'invoice', referenceNo: 'SUP-006-INVOICE', credit: 100),
      AccountTransaction(id: 'payment', accountType: 'supplier', accountId: 's6', accountName: 'SUP-006 supplier', date: DateTime.utc(2038, 2, 10), type: 'paymentPaid', referenceId: 'payment', referenceNo: 'SUP-006-PAYMENT', debit: 33.25),
      AccountTransaction(id: 'end', accountType: 'supplier', accountId: 's6', accountName: 'SUP-006 supplier', date: to, type: 'adjustment', referenceId: 'end', referenceNo: 'SUP-006-END', debit: 0.006),
      AccountTransaction(id: 'deleted', accountType: 'supplier', accountId: 's6', accountName: 'SUP-006 supplier', date: DateTime.utc(2038, 2, 12), type: 'adjustment', referenceId: 'deleted', referenceNo: 'SUP-006-DELETED', debit: 900, deletedAt: DateTime.utc(2038, 2, 13)),
    ];
    final calc = AccountStatementPdfService.calculateAccountStatement(transactions: rows, from: from, to: to);
    expect(calc.openingBalance, -52.5);
    expect(calc.lines.map((line) => line.reference).toList(), <String>['SUP-006-INVOICE', 'SUP-006-PAYMENT', 'SUP-006-END']);
    expect(calc.totalDebit, closeTo(33.256, 0.000001));
    expect(calc.totalCredit, 100);
    expect(calc.closingBalance, closeTo(-119.244, 0.000001));
    final pdf = await AccountStatementPdfService.buildAccountStatementPdf(
      accountType: 'supplier', accountName: 'SUP-006 supplier', transactions: rows,
      from: from, to: to, profile: StoreProfile.defaults,
    );
    _expectPdfArtifact(pdf);
  });
}
