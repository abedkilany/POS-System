import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/manufacturing_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _CapturedPrintingPlatform extends PrintingPlatform {
  LayoutCallback? capturedLayout;
  String? capturedName;

  @override
  Future<PrintingInfo> info() async => PrintingInfo.unavailable;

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
    capturedLayout = onLayout;
    capturedName = name;
    return true;
  }

  @override
  Future<List<Printer>> listPrinters() async => const <Printer>[];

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
  ) async => true;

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
  ) async* {}
}

Widget _manufacturingHarness(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: ManufacturingPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-MFG-011 recipe row sends its estimated PDF to printing',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-print-component',
        code: 'M02-W1-PRINT-COMP',
        name: 'M02 W1 print component',
        stock: 0,
        cost: 7,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-print-output',
        code: 'M02-W1-PRINT-OUTPUT',
        name: 'M02 W1 print output',
        stock: 0,
        cost: 0,
      ));
      final bom = await store.inventory.createBillOfMaterials(
        name: 'M02 W1 printable recipe',
        outputProductId: 'm02-w1-print-output',
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'm02-w1-print-component',
            productName: '',
            quantity: 3,
            unitCost: 0,
          ),
        ],
      );
      final previousPlatform = PrintingPlatform.instance;
      final capturedPlatform = _CapturedPrintingPlatform();
      PrintingPlatform.instance = capturedPlatform;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(_manufacturingHarness(store));
      await tester.pumpAndSettle();
      final printButton = find.byIcon(Icons.print_outlined);
      expect(printButton, findsOneWidget);
      await tester.tap(printButton);
      await tester.pumpAndSettle();

      expect(capturedPlatform.capturedName, bom.name);
      expect(capturedPlatform.capturedLayout, isNotNull);
      final pdfBytes = await capturedPlatform.capturedLayout!(PdfPageFormat.a4);
      expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
      expect(pdfBytes.length, greaterThan(500));
    },
  );
}
