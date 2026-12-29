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
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/barcode/barcode_labels_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _HeldPrintingPlatform extends PrintingPlatform {
  final Completer<void> dispatchStarted = Completer<void>();
  final Completer<bool> finishDispatch = Completer<bool>();
  int dispatchCount = 0;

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
    await onLayout(format);
    dispatchCount++;
    if (!dispatchStarted.isCompleted) dispatchStarted.complete();
    return finishDispatch.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RejectingPrintingPlatform extends PrintingPlatform {
  int dispatchCount = 0;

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
    await onLayout(format);
    dispatchCount++;
    return false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'overlapping barcode label print taps dispatch only one active request',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final previous = PrintingPlatform.instance;
      final platform = _HeldPrintingPlatform();
      PrintingPlatform.instance = platform;
      addTearDown(() => PrintingPlatform.instance = previous);

      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'r17-a02-barcode-concurrency',
        code: 'R17-A02-BARCODE-CONCURRENCY',
        name: 'R17 A02 Barcode Concurrency',
        stock: 0,
      ).copyWith(barcode: 'R17A02CONCURRENCY');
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
      await tester.tap(printButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final dialog = find.byType(AlertDialog).last;
      await tester.tap(find.descendant(of: dialog, matching: find.text('Print')));
      await tester.pump(const Duration(milliseconds: 100));
      await platform.dispatchStarted.future;

      await tester.tap(printButton, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(platform.dispatchCount, 1);
      expect(tester.widget<FilledButton>(find.ancestor(
        of: printButton,
        matching: find.byType(FilledButton),
      ).first).onPressed, isNull);

      platform.finishDispatch.complete(true);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(platform.dispatchCount, 1);
    },
  );

  // Settings are saved before the external output boundary. A rejected
  // dispatch therefore leaves those preferences persisted; this is bounded
  // partial-failure evidence, not a printer receipt or rollback guarantee.
  testWidgets(
    'rejected barcode dispatch leaves selected settings persisted before output',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final previous = PrintingPlatform.instance;
      final platform = _RejectingPrintingPlatform();
      PrintingPlatform.instance = platform;
      addTearDown(() => PrintingPlatform.instance = previous);

      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'r17-a02-barcode-failure-atomicity',
        code: 'R17-A02-BARCODE-FAILURE',
        name: 'R17 A02 Barcode Failure',
        stock: 0,
      ).copyWith(barcode: 'R17A02FAILURE');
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
      await tester.tap(find.text('Print barcodes (1)'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byType(SwitchListTile));
      await tester.pump(const Duration(milliseconds: 100));
      final dialog = find.byType(AlertDialog).last;
      await tester.tap(find.descendant(of: dialog, matching: find.text('Print')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(platform.dispatchCount, 1);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys(),
        containsAll(<String>{
          'barcode_label_production_date',
          'barcode_label_margin_mm',
          'barcode_label_font_size',
          'barcode_label_height',
          'barcode_label_width',
          'barcode_label_logo_width',
          'barcode_label_element_offsets',
          'barcode_label_expiry_date',
          'barcode_label_weight',
          'barcode_label_show_price',
        }),
      );
      expect(prefs.getString('barcode_label_production_date'), '');
      expect(prefs.getString('barcode_label_expiry_date'), '');
      expect(prefs.getString('barcode_label_weight'), '');
      expect(prefs.getBool('barcode_label_show_price'), true);
      expect(prefs.getDouble('barcode_label_font_size'), 8);
    },
  );
}
