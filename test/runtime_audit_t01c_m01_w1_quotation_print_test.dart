import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/quotations_page.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _QuotationPrintObserver extends PrintingPlatform {
  int calls = 0;
  String lastName = '';
  Uint8List? lastBytes;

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
    lastName = name;
    lastBytes = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only quotation print dispatch is observed.');
}

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'm01-w1-quo004-product',
      code: 'M01-W1-QUO004',
      name: 'M01 W1 quotation print item',
      stock: 0,
      price: 14,
      cost: 4,
    ));
    await store.commerce.createSaleQuotation(
      customerName: 'M01 W1 quotation print customer',
      items: const <SaleItem>[
        SaleItem(
          productId: 'm01-w1-quo004-product',
          productName: 'M01 W1 quotation print item',
          quantity: 2,
          unitPrice: 14,
        ),
      ],
      discount: 3,
    );
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('QUO-004 print action produces a PDF for the saved quotation',
      (tester) async {
    final observer = _QuotationPrintObserver();
    final previousPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = observer;
    addTearDown(() => PrintingPlatform.instance = previousPlatform);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: QuotationsPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(QuotationsPage)));
    await tester.tap(find.byTooltip(tr.text('print')).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(observer.calls, 1);
    expect(observer.lastName, contains('QTN-'));
    expect(observer.lastBytes, isNotNull);
    expect(observer.lastBytes!.length, greaterThan(100));
    expect(String.fromCharCodes(observer.lastBytes!.take(5)), '%PDF-');
  });
}
