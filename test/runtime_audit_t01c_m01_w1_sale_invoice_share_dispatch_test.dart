import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _InvoiceShareDispatchObserver extends PrintingPlatform {
  int calls = 0;
  String filename = '';

  @override
  Future<bool> sharePdf(
    Uint8List bytes,
    String filename,
    Rect bounds,
    String? subject,
    String? body,
    List<String>? emails,
  ) async {
    calls += 1;
    this.filename = filename;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only invoice share dispatch is observed.');
}

Widget _salesApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'SAL-019.normal invoice history action dispatches a share request',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-sal019-share-product',
          code: 'M01-W1-SAL019-SHARE',
          name: 'M01 W1 Invoice Share Product',
          stock: 4,
          price: 12,
          cost: 5,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w1-sal019-customer',
        customerName: 'M01 W1 Invoice Share Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w1-sal019-share-product',
            productName: 'M01 W1 Invoice Share Product',
            quantity: 1,
            unitPrice: 12,
          ),
        ],
      );
      final observer = _InvoiceShareDispatchObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text(tr.text('recent_invoices')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(sale.invoiceNo).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(OutlinedButton, tr.text('share_pdf')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(observer.calls, 1);
      expect(observer.filename, '${sale.invoiceNo}.pdf');
      expect(store.commerce.sales.where((current) => current.id == sale.id),
          hasLength(1));
    },
  );
}
