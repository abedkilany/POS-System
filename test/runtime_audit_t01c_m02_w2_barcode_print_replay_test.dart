import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/barcode/barcode_labels_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Evidence status: NOT_RUN. A rejected platform attempt followed by the same
// print action dispatches another layout callback; no replay receipt exists.
class _CapturingPrintingPlatform extends PrintingPlatform {
  final List<Uint8List> documents = <Uint8List>[];
  final List<bool> layoutResults = <bool>[];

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
    documents.add(await onLayout(format));
    // The first platform job is rejected after its layout callback has run;
    // the next same-intent submission is accepted.
    final result = layoutResults.isNotEmpty;
    layoutResults.add(result);
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

bool _hasPdfHeader(Uint8List bytes) =>
    bytes.length > 5 && String.fromCharCodes(bytes.take(5)) == '%PDF-';

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-BAR-002-RI-01 retry after rejected barcode print dispatches again',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final PrintingPlatform priorPlatform = PrintingPlatform.instance;
      final capture = _CapturingPrintingPlatform();
      PrintingPlatform.instance = capture;
      addTearDown(() => PrintingPlatform.instance = priorPlatform);

      final AppStore store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w2-barcode-replay-product',
        code: 'M02-W2-BAR-REPLAY',
        name: 'M02 W2 Replay Label',
        stock: 0,
      ).copyWith(barcode: 'M02W2REPLAY');
      await store.catalog.addOrUpdateProduct(product);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(body: BarcodeLabelsPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final printButton = find.text('Print barcodes (1)');
      expect(printButton, findsOneWidget);

      Future<void> repeatSamePrintIntent() async {
        await tester.tap(printButton);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        final dialog = find.byType(AlertDialog).last;
        await tester.tap(find.descendant(of: dialog, matching: find.text('Print')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await repeatSamePrintIntent();
      expect(capture.layoutResults, <bool>[false]);
      final prefs = await SharedPreferences.getInstance();
      final optionsAfterRejectedAttempt = <String, Object?>{
        'productionDate': prefs.getString('barcode_label_production_date'),
        'expiryDate': prefs.getString('barcode_label_expiry_date'),
        'showPrice': prefs.getBool('barcode_label_show_price'),
        'fontSize': prefs.getDouble('barcode_label_font_size'),
      };
      await repeatSamePrintIntent();

      expect(capture.documents, hasLength(2));
      expect(capture.layoutResults, <bool>[false, true]);
      expect(capture.documents, everyElement(predicate<Uint8List>(_hasPdfHeader)));
      expect(
        <String, Object?>{
          'productionDate': prefs.getString('barcode_label_production_date'),
          'expiryDate': prefs.getString('barcode_label_expiry_date'),
          'showPrice': prefs.getBool('barcode_label_show_price'),
          'fontSize': prefs.getDouble('barcode_label_font_size'),
        },
        optionsAfterRejectedAttempt,
      );
      expect(
        store.catalog.products.singleWhere((item) => item.id == product.id).barcode,
        product.barcode,
      );
      final durable = (await BusinessSqliteStore.readProducts(
        SqliteMigrationManager.database!,
      )).singleWhere((item) => item.id == product.id);
      expect(durable.barcode, product.barcode);
    },
  );
}
