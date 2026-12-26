import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/barcode_label_pdf_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/barcode/barcode_labels_page.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/store_profile.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-BAR-002-X-01 show-price option changes the emitted label PDF',
    () async {
      final product = Product(
        id: 'm02-w3-label-product',
        name: 'Label price witness',
        code: 'M02-W3-LABEL',
        price: 32.75,
        originalPrice: 32.75,
        cost: 11,
        stock: 4,
        category: 'Audit fixtures',
        barcode: 'M02-W3-LABEL-001',
      );
      final item = BarcodeLabelItem(
        product: product,
        quantity: 1,
        price: 32.75,
        priceCurrency: 'USD',
      );

      final hiddenPricePdf = await BarcodeLabelPdfService.buildPdf(
        items: <BarcodeLabelItem>[item],
        profile: StoreProfile.defaults,
        options: const BarcodeLabelPrintOptions(showPrice: false),
      );
      final shownPricePdf = await BarcodeLabelPdfService.buildPdf(
        items: <BarcodeLabelItem>[item],
        profile: StoreProfile.defaults,
        options: const BarcodeLabelPrintOptions(showPrice: true),
      );

      expect(hiddenPricePdf, isNotEmpty);
      expect(shownPricePdf, isNotEmpty);
      expect(shownPricePdf, isNot(equals(hiddenPricePdf)));
      expect(
        String.fromCharCodes(shownPricePdf),
        contains('/Count 1'),
      );
      expect(
        String.fromCharCodes(hiddenPricePdf),
        contains('/Count 1'),
      );
    },
  );

  testWidgets(
    'AUD-T01C-M02-W3-BAR-002-X-02 selected catalog label persists show-price and sends that output to printing',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        Product(
          id: 'm02-w3-label-route-product',
          name: 'Route price witness',
          code: 'M02-W3-ROUTE',
          price: 32.75,
          originalPrice: 32.75,
          cost: 11,
          stock: 4,
          category: 'Audit fixtures',
          barcode: 'M02-W3-ROUTE-001',
        ),
      );
      final previousPrinting = PrintingPlatform.instance;
      final printing = _CapturingPrintingPlatform();
      PrintingPlatform.instance = printing;
      addTearDown(() => PrintingPlatform.instance = previousPrinting);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: Scaffold(body: BarcodeLabelsPage(store: store)),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining('Print barcodes'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final labels = AppLocalizations.of(
        tester.element(find.byType(BarcodeLabelsPage)),
      );
      await tester.tap(find.text(labels.text('barcode_show_price')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(labels.text('print')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(await SharedPreferences.getInstance().then(
        (prefs) => prefs.getBool('barcode_label_show_price'),
      ), isTrue);
      expect(printing.name, 'barcode-labels');
      expect(printing.pdfBytes, isNotNull);
      expect(printing.pdfBytes, isNotEmpty);
      final hiddenPricePdf = await BarcodeLabelPdfService.buildPdf(
        items: <BarcodeLabelItem>[
          BarcodeLabelItem(
            product: store.catalog.products.single,
            quantity: 1,
            price: 32.75,
            priceCurrency: 'USD',
          ),
        ],
        profile: store.runtime.profile,
        options: const BarcodeLabelPrintOptions(showPrice: false),
      );
      expect(printing.pdfBytes, isNot(equals(hiddenPricePdf)));
    },
  );
}

class _CapturingPrintingPlatform extends PrintingPlatform {
  Uint8List? pdfBytes;
  String? name;

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String documentName,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
    bool windowsModernDialog,
  ) async {
    name = documentName;
    pdfBytes = await onLayout(format);
    return true;
  }

  @override
  Future<PrintingInfo> info() async => PrintingInfo.unavailable;

  @override
  Future<List<Printer>> listPrinters() async => <Printer>[];

  @override
  Future<Printer?> pickPrinter(Rect bounds) async => null;

  @override
  Future<bool> sharePdf(
    Uint8List bytes,
    String filename,
    Rect bounds,
    String? subject,
    String? body,
    List<String>? emails,
  ) async => false;

  @override
  Future<Uint8List> convertHtml(
    String html,
    String? baseUrl,
    PdfPageFormat format,
  ) async => Uint8List(0);

  @override
  Stream<PdfRaster> raster(
    Uint8List document,
    List<int>? pages,
    double dpi,
  ) => const Stream<PdfRaster>.empty();
}
