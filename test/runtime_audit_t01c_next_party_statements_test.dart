import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/contracts/commerce_defaults.dart';
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/core/services/customer_receivables_pdf_service.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/features/customers/customers_page.dart';
import 'package:ventio/models/account_transaction.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/store_profile.dart';

import 'helpers/runtime_audit_pdf_text.dart';
import 'helpers/runtime_audit_print_observer.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _persistLedgerRows(
  M03Fixture fixture,
  Iterable<AccountTransaction> rows,
) async {
  final identity = fixture.store.runtime.identity;
  await fixture.database.transaction(() async {
    for (final row in rows) {
      final at = row.date.toIso8601String();
      await fixture.database.customStatement('''
        INSERT INTO account_transactions
          (id, entity_type, created_at, updated_at, store_id, branch_id,
           account_type, account_id, account_name, transaction_date,
           transaction_type, reference_id, reference_no, debit, credit, deleted_at)
        VALUES (?, 'accountTransaction', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''', [
        row.id, at, at, identity.storeId, identity.branchId, row.accountType,
        row.accountId, row.accountName, at, row.type, row.referenceId,
        row.referenceNo, row.debit, row.credit, row.deletedAt?.toIso8601String() ?? '',
      ]);
    }
  });
  await fixture.store.accounting.refreshFromSqlite();
}

RuntimeAuditPrintObserver _installPrintObserver() {
  final previous = PrintingPlatform.instance;
  final observer = RuntimeAuditPrintObserver();
  PrintingPlatform.instance = observer;
  addTearDown(() => PrintingPlatform.instance = previous);
  return observer;
}

String _decodedReceipt(RuntimeAuditPrintObserver observer) {
  final bytes = observer.outputs.single;
  _expectPdfArtifact(bytes);
  return decodeRuntimeAuditPdfText(bytes).replaceAll(RegExp(r'\s+'), ' ');
}

void _expectOrdered(String text, List<String> cells) {
  var next = 0;
  for (final cell in cells) {
    final index = text.indexOf(cell, next);
    expect(index, greaterThanOrEqualTo(next), reason: 'Missing ordered cell $cell');
    next = index + cell.length;
  }
}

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
    final fixture = await M03Fixture.open();
    await _persistLedgerRows(fixture, rows);
    final stored = fixture.store.accounting.transactionsForAccount(
      rows.first.accountType, rows.first.accountId,
    );
    final calc = AccountStatementPdfService.calculateAccountStatement(transactions: stored, from: from, to: to);
    expect(calc.openingBalance, -40);
    expect(calc.lines.map((line) => line.reference).toList(), <String>['CUS-007-SALE', 'CUS-007-PAYMENT', 'CUS-007-END']);
    expect(calc.lines.map((line) => line.balance).toList(), <double>[60, 40, 45]);
    expect(calc.totalDebit, 105);
    expect(calc.totalCredit, 20);
    expect(calc.closingBalance, 45);
    final observer = _installPrintObserver();
    expect(await AccountStatementPdfService.printAccountStatement(
      requestId: 'cus007-sql-calculation',
      accountType: 'customer', accountName: accountName, transactions: stored,
      from: from, to: to, profile: StoreProfile.defaults,
    ), PrintDispatchOutcome.accepted);
    final text = _decodedReceipt(observer);
    _expectOrdered(text, ['CUS-007-SALE', 'CUS-007-PAYMENT', 'CUS-007-END']);
    for (final id in ['CUS-007-PRIOR', 'CUS-007-DELETED', 'CUS-007-FUTURE']) {
      expect(text, isNot(contains(id)));
    }
    for (final amount in [r'$-40.00', r'$105.00', r'$20.00', r'$45.00']) {
      expect(text, contains(amount));
    }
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

  testWidgets(
    'CUS-008 mounted unpaid accounts decodes ordered ledger balances and retains the accepted intent after reopen',
    (tester) async {
      m03UseWideView(tester);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-cus008-'),
      ))!;
      final file = File('${directory.path}/receivables.sqlite');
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

      const balances = <(String, String, double)>[
        ('cus008-small', 'Small fixture customer', 30.25),
        ('cus008-large', 'Largest fixture customer', 75.5),
        ('cus008-settled', 'Settled fixture customer', 0),
        ('cus008-overpaid', 'Overpaid fixture customer', -12),
        ('cus008-threshold', 'Below threshold fixture customer', 0.0001),
      ];
      await tester.runAsync(() async {
        for (final (id, name, _) in balances) {
          await fixture.store.commerce.addOrUpdateCustomer(
            Customer(id: id, name: name, phone: id, address: ''),
          );
        }
        await _persistLedgerRows(fixture, [
          for (final (id, name, balance) in balances)
            AccountTransaction(
              id: '$id-ledger', accountId: id, accountName: name,
              accountType: 'customer', date: DateTime.utc(2037, 2, 1),
              type: 'adjustment', referenceId: id, referenceNo: id,
              debit: balance > 0 ? balance : 0,
              credit: balance < 0 ? -balance : 0,
            ),
          AccountTransaction(
            id: 'cus008-walkin-ledger',
            accountId: CommerceDefaults.walkInCustomerId,
            accountName: CommerceDefaults.walkInCustomerName,
            accountType: 'customer', date: DateTime.utc(2037, 2, 1),
            type: 'adjustment', referenceId: 'cus008-walkin',
            referenceNo: 'cus008-walkin', debit: 500,
          ),
        ]);
      });

      final observer = _installPrintObserver()..reject = true;
      Future<void> mountPage() async {
        await tester.pumpWidget(m03App(Scaffold(
          body: CustomersPage(store: fixture.store),
        )));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }
      Future<void> tapPrint() async {
        await tester.tap(find.text('Print Unpaid Customer Accounts'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      Future<List<String>> scalars(String prefix) async =>
          (await tester.runAsync(() async => (await fixture.database.customSelect(
            "SELECT value FROM settings WHERE key LIKE '$prefix%' ORDER BY key",
          ).get()).map((row) => row.read<String>('value')).toList()))!;
      Future<List<Object?>> receiptStates() async =>
          (await scalars('print_dispatch_receipt_v1_'))
              .map((value) => (jsonDecode(value) as Map)['state']).toList();
      Future<String> currentRequest() async =>
          (await scalars('print_intent_v1_')).single;

      await mountPage();
      await tapPrint();
      expect(observer.calls, 1);
      expect(observer.outputs, isEmpty);
      expect(await receiptStates(), isEmpty);
      final originalId = await currentRequest();

      observer.reject = false;
      await tapPrint();
      expect(observer.calls, 2);
      expect(await currentRequest(), originalId);
      expect(await receiptStates(), ['accepted']);
      final text = _decodedReceipt(observer);
      _expectOrdered(text, ['Largest fixture customer', 'Small fixture customer']);
      for (final label in [
        'Settled fixture customer', 'Overpaid fixture customer',
        'Below threshold fixture customer', CommerceDefaults.walkInCustomerName,
      ]) {
        expect(text, isNot(contains(label)));
      }
      for (final value in [r'$75.50', r'$30.25', r'$105.75']) {
        expect(text, contains(value));
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(() => open(preserve: true)))!;
      await mountPage();
      await tapPrint();
      expect(observer.calls, 2);
      expect(find.text('Reprint unpaid accounts?'), findsOneWidget);
      expect(await currentRequest(), originalId);

      observer.loseResponse = true;
      await tester.tap(find.widgetWithText(FilledButton, 'Reprint'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 3);
      expect(await receiptStates(), unorderedEquals(['accepted', 'unknown']));
      expect(find.text('Print status unknown'), findsOneWidget);
      final unknownId = await currentRequest();
      expect(unknownId, isNot(originalId));
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tapPrint();
      expect(observer.calls, 3);
      expect(await currentRequest(), unknownId);
      expect(find.text('Print status unknown'), findsOneWidget);
      observer.loseResponse = false;
      await tester.tap(find.widgetWithText(FilledButton, 'Print again'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 4);
      expect(await currentRequest(), isNot(unknownId));
      expect(await receiptStates(), unorderedEquals(['accepted', 'unknown', 'accepted']));
      final ledgerRows = (await tester.runAsync(() => fixture.database.customSelect(
        "SELECT id FROM account_transactions WHERE id LIKE 'cus008-%-ledger'",
      ).get()))!;
      expect(ledgerRows, hasLength(6));
    },
  );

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
    final fixture = await M03Fixture.open();
    await _persistLedgerRows(fixture, rows);
    final stored = fixture.store.accounting.transactionsForAccount(
      rows.first.accountType, rows.first.accountId,
    );
    final calc = AccountStatementPdfService.calculateAccountStatement(transactions: stored, from: from, to: to);
    expect(calc.openingBalance, -52.5);
    expect(calc.lines.map((line) => line.reference).toList(), <String>['SUP-006-INVOICE', 'SUP-006-PAYMENT', 'SUP-006-END']);
    expect(calc.totalDebit, closeTo(33.256, 0.000001));
    expect(calc.totalCredit, 100);
    expect(calc.closingBalance, closeTo(-119.244, 0.000001));
    final observer = _installPrintObserver();
    expect(await AccountStatementPdfService.printAccountStatement(
      requestId: 'sup006-sql-calculation',
      accountType: 'supplier', accountName: 'SUP-006 supplier', transactions: stored,
      from: from, to: to, profile: StoreProfile.defaults,
    ), PrintDispatchOutcome.accepted);
    final text = _decodedReceipt(observer);
    _expectOrdered(text, ['SUP-006-INVOICE', 'SUP-006-PAYMENT', 'SUP-006-END']);
    expect(text, isNot(contains('SUP-006-PRIOR')));
    expect(text, isNot(contains('SUP-006-DELETED')));
    for (final amount in [r'$-52.50', r'$33.26', r'$100.00', r'$-119.24']) {
      expect(text, contains(amount));
    }
  });
}
