import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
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
}
