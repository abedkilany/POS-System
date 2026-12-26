import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/customers/customers_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _ReceivablePrintObserver extends PrintingPlatform {
  _ReceivablePrintObserver({this.hold});

  final Completer<void>? hold;
  int calls = 0;
  final names = <String>[];
  final output = Completer<Uint8List>();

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
    names.add(name);
    if (hold != null) await hold!.future;
    final bytes = await onLayout(format);
    if (!output.isCompleted) output.complete(bytes);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only receivable print dispatch is observed.');
}

Future<void> _setActor(AppStore store, {required bool canPrint}) async {
  final permissions = <String>{AppPermission.customersView};
  if (canPrint) permissions.add(AppPermission.customersLedgerView);
  final id = canPrint ? 'm01-w3-cus008-ledger-reader' : 'm01-w3-cus008-viewer';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: id,
      fullName: id,
      username: id,
      roleId: id,
      passwordHash: '',
      extraPermissions: permissions,
    ),
    currentRole: id,
    permissions: permissions,
    rememberLogin: false,
  );
}

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: CustomersPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-CUS008-NORMAL
  // AUD-T01C-M01-W3-CUS008-INVALID-BOUNDARY
  // AUD-T01C-M01-W3-CUS008-PERMISSIONS
  // AUD-T01C-M01-W3-CUS008-CALCULATION
  // AUD-T01C-M01-W3-CUS008-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-CUS008-CROSS-MODULE
  // AUD-T01C-M01-W3-CUS008-CONCURRENCY
  // AUD-T01C-M01-W3-CUS008-RETRY_IDEMPOTENCY
  testWidgets(
    'AUD-T01C-M01-W3-CUS008: ledger permission gates receivable report dispatch and prints a PDF from the customer ledger',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateCustomer(Customer(
          id: 'm01-w3-cus008-customer',
          name: 'W3 Receivable Customer',
          phone: '555-0808',
          address: 'W3 Test Road',
        ));
        await ready.catalog.addOrUpdateProduct(Product(
          id: 'm01-w3-cus008-product',
          code: 'W3-CUS008',
          name: 'W3 Receivable Item',
          price: 20,
          cost: 9,
          stock: 10,
          category: 'Audit',
        ));
        await ready.commerce.createSale(
          customerId: 'm01-w3-cus008-customer',
          customerName: 'W3 Receivable Customer',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <SaleItem>[
            SaleItem(
              productId: 'm01-w3-cus008-product',
              productName: 'W3 Receivable Item',
              unitPrice: 20,
              quantity: 2,
            ),
          ],
        );
        await ready.accounting.settleAccountPayment(
          accountType: 'customer',
          accountId: 'm01-w3-cus008-customer',
          accountName: 'W3 Receivable Customer',
          amount: 15,
          paymentMethod: 'Bank transfer',
          referenceNo: 'W3-CUS008-PARTIAL',
          idempotencyKey: 'm01-w3-cus008-partial-payment',
        );
        await ready.commerce.addOrUpdateCustomer(Customer(
          id: 'm01-w3-cus008-settled-customer',
          name: 'W3 Settled Customer',
          phone: '555-0809',
          address: 'W3 Settled Road',
        ));
        await ready.commerce.createSale(
          customerId: 'm01-w3-cus008-settled-customer',
          customerName: 'W3 Settled Customer',
          paymentMethod: 'Cash',
          paymentStatus: 'paid',
          items: const <SaleItem>[
            SaleItem(
              productId: 'm01-w3-cus008-product',
              productName: 'W3 Receivable Item',
              unitPrice: 20,
              quantity: 1,
            ),
          ],
        );
        expect(
          ready.accounting.accountBalance('customer', 'm01-w3-cus008-customer'),
          25,
        );
        expect(
          ready.accounting
              .accountBalance('customer', 'm01-w3-cus008-settled-customer'),
          0,
        );
        await _setActor(ready, canPrint: false);
        return ready;
      }))!;

      final releasePrint = Completer<void>();
      final observer = _ReceivablePrintObserver(hold: releasePrint);
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      final durableCustomer = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT name, phone FROM customers WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>('m01-w3-cus008-customer'),
            ],
          ).getSingle());
      expect(durableCustomer!.data['name'], 'W3 Receivable Customer');
      expect(durableCustomer.data['phone'], '555-0808');
      final persistedSales = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT COUNT(*) AS n, SUM(total) AS total FROM sales '
            "WHERE customer_id = 'm01-w3-cus008-customer' AND deleted_at = ''",
          ).getSingle());
      expect(persistedSales!.read<int>('n'), 1);
      expect(persistedSales.read<double>('total'), 40);
      final persistedPayment = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT customer_id, amount, status FROM receipt_vouchers "
            "WHERE idempotency_key = 'm01-w3-cus008-partial-payment' "
            "AND deleted_at = ''",
          ).getSingle());
      expect(persistedPayment!.read<String>('customer_id'),
          'm01-w3-cus008-customer');
      expect(persistedPayment.read<double>('amount'), 15);
      expect(persistedPayment.read<String>('status'), 'posted');

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Print unpaid customer accounts'), findsNothing);
      expect(observer.calls, 0);

      await tester.runAsync(() => _setActor(store, canPrint: true));
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final printButton = find.text('Print unpaid customer accounts');
      expect(printButton, findsOneWidget);
      await tester.tap(printButton);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      await tester.tap(printButton);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      releasePrint.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final bytes = await tester.runAsync(
        () => observer.output.future.timeout(const Duration(seconds: 10)),
      );
      expect(observer.calls, 1);
      expect(observer.names, <String>['unpaid-customer-accounts']);
      expect(String.fromCharCodes(bytes!), startsWith('%PDF-'));
      expect(bytes.length, greaterThan(500));
      await tester.tap(printButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      // A replay is a second external print dispatch; it is not deduplicated.
      expect(observer.calls, 2);
      expect(
        store.accounting.accountBalance('customer', 'm01-w3-cus008-customer'),
        25,
      );
      final customerAfterPrint = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT name, phone FROM customers WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>('m01-w3-cus008-customer'),
            ],
          ).getSingle());
      expect(customerAfterPrint!.data, durableCustomer.data);
      final saleAfterPrint = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT COUNT(*) AS n, SUM(total) AS total FROM sales '
            "WHERE customer_id = 'm01-w3-cus008-customer' AND deleted_at = ''",
          ).getSingle());
      expect(saleAfterPrint!.read<int>('n'), persistedSales.read<int>('n'));
      expect(saleAfterPrint.read<double>('total'),
          persistedSales.read<double>('total'));
      final paymentAfterPrint = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT customer_id, amount, status FROM receipt_vouchers "
            "WHERE idempotency_key = 'm01-w3-cus008-partial-payment' "
            "AND deleted_at = ''",
          ).getSingle());
      expect(paymentAfterPrint!.data, persistedPayment.data);
      expect(tester.takeException(), isNull);
    },
  );

  // AUD-T01C-M01-W3-CUS008-EMPTY-REPORT
  testWidgets(
    'unpaid customer report emits a valid PDF when the source has no receivables',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateCustomer(Customer(
          id: 'm01-w3-cus008-no-receivable',
          name: 'W3 No Receivable Customer',
          phone: '555-0810',
          address: 'W3 Empty Report Road',
        ));
        await _setActor(ready, canPrint: true);
        return ready;
      }))!;

      final observer = _ReceivablePrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final printButton = find.text('Print unpaid customer accounts');
      expect(printButton, findsOneWidget);
      expect(store.accounting.accountBalance(
          'customer', 'm01-w3-cus008-no-receivable'), 0);
      await tester.tap(printButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      expect(observer.names, <String>['unpaid-customer-accounts']);
      final bytes = await tester.runAsync(
        () => observer.output.future.timeout(const Duration(seconds: 10)),
      );
      expect(String.fromCharCodes(bytes!), startsWith('%PDF-'));
      expect(bytes.length, greaterThan(500));
      expect(store.accounting.accountBalance(
          'customer', 'm01-w3-cus008-no-receivable'), 0);
      expect(tester.takeException(), isNull);
    },
  );
}
