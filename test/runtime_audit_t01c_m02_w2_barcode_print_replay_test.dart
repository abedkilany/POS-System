import 'dart:async';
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

class _GatePrintingPlatform extends PrintingPlatform {
  final Completer<void> bothJobsEntered = Completer<void>();
  final Completer<void> releaseJobs = Completer<void>();
  final List<Uint8List> documents = <Uint8List>[];
  int activeJobs = 0;
  int maxActiveJobs = 0;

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
    activeJobs += 1;
    if (activeJobs > maxActiveJobs) maxActiveJobs = activeJobs;
    documents.add(await onLayout(format));
    if (activeJobs == 2 && !bothJobsEntered.isCompleted) {
      bothJobsEntered.complete();
    }
    await releaseJobs.future;
    activeJobs -= 1;
    return true;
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
      final db = SqliteMigrationManager.database!;
      final durableBefore = (await BusinessSqliteStore.readProducts(db))
          .singleWhere((item) => item.id == product.id);
      expect(durableBefore.name, product.name);
      expect(durableBefore.code, product.code);
      expect(durableBefore.barcode, product.barcode);

      Future<void> mountLabelsPage() async {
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
      }

      await mountLabelsPage();
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Future<void> openPrintDialog() async {
        final printButton = find.text('Print barcodes (1)');
        expect(printButton, findsOneWidget);
        await tester.tap(printButton);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      Future<void> submitPrintDialog() async {
        final dialog = find.byType(AlertDialog).last;
        await tester.tap(find.descendant(of: dialog, matching: find.text('Print')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await openPrintDialog();
      await tester.enterText(find.byType(TextField).first, '02/01/2026');
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await submitPrintDialog();
      expect(capture.layoutResults, <bool>[false]);
      final prefs = await SharedPreferences.getInstance();
      final optionsAfterRejectedAttempt = <String, Object?>{
        'productionDate': prefs.getString('barcode_label_production_date'),
        'expiryDate': prefs.getString('barcode_label_expiry_date'),
        'showPrice': prefs.getBool('barcode_label_show_price'),
        'fontSize': prefs.getDouble('barcode_label_font_size'),
      };
      expect(optionsAfterRejectedAttempt['productionDate'], '02/01/2026');
      final durableAfterRejectedAttempt = (await BusinessSqliteStore.readProducts(db))
          .singleWhere((item) => item.id == product.id);
      expect(durableAfterRejectedAttempt.name, durableBefore.name);
      expect(durableAfterRejectedAttempt.code, durableBefore.code);
      expect(durableAfterRejectedAttempt.barcode, durableBefore.barcode);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await mountLabelsPage();
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await openPrintDialog();
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller?.text,
        '02/01/2026',
      );
      await submitPrintDialog();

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
      final durable = (await BusinessSqliteStore.readProducts(db))
          .singleWhere((item) => item.id == product.id);
      expect(durable.name, durableBefore.name);
      expect(durable.code, durableBefore.code);
      expect(durable.barcode, product.barcode);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W2-BAR-002-C-01 separate label pages overlap platform jobs',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final PrintingPlatform priorPlatform = PrintingPlatform.instance;
      final capture = _GatePrintingPlatform();
      PrintingPlatform.instance = capture;
      addTearDown(() {
        if (!capture.releaseJobs.isCompleted) capture.releaseJobs.complete();
        PrintingPlatform.instance = priorPlatform;
      });

      final AppStore store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w2-barcode-concurrency-product',
        code: 'M02-W2-BAR-CONCURRENCY',
        name: 'M02 W2 Concurrent Label',
        stock: 0,
      ).copyWith(barcode: 'M02W2CONCURRENT');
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
        home: Scaffold(
          body: Row(
            children: <Widget>[
              Expanded(child: BarcodeLabelsPage(store: store)),
              Expanded(child: BarcodeLabelsPage(store: store)),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final checkboxes = find.byType(Checkbox);
      expect(checkboxes, findsNWidgets(2));
      await tester.tap(checkboxes.at(0));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(checkboxes.at(1));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Future<void> submitPage(int index) async {
        await tester.tap(find.text('Print barcodes (1)').at(index));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        final dialog = find.byType(AlertDialog).last;
        await tester.tap(
          find.descendant(of: dialog, matching: find.text('Print')),
        );
        await tester.pump();
      }

      await submitPage(0);
      await submitPage(1);
      await tester.runAsync(() => capture.bothJobsEntered.future);
      expect(capture.maxActiveJobs, 2);
      expect(capture.documents, hasLength(2));
      expect(capture.documents, everyElement(predicate<Uint8List>(_hasPdfHeader)));

      final durable = (await BusinessSqliteStore.readProducts(
        SqliteMigrationManager.database!,
      )).singleWhere((item) => item.id == product.id);
      expect(durable.name, product.name);
      expect(durable.code, product.code);
      expect(durable.barcode, product.barcode);
      capture.releaseJobs.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(capture.activeJobs, 0);
    },
  );
}
