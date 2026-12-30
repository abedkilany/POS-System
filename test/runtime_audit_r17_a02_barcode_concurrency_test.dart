import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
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
  final List<Uint8List> documents = <Uint8List>[];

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
    dispatchCount++;
    return false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AcceptingPrintingPlatform extends PrintingPlatform {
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
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SequencedPrintingPlatform extends PrintingPlatform {
  final List<bool> results = <bool>[false, true, true];
  final List<Uint8List> documents = <Uint8List>[];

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
    return results[documents.length - 1];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ErrorOncePrintingPlatform extends PrintingPlatform {
  int attempts = 0;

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
    attempts++;
    if (attempts == 1) throw StateError('spooler connection was interrupted');
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BeforeLayoutFailurePrintingPlatform extends PrintingPlatform {
  int attempts = 0;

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
    attempts++;
    throw StateError('could not start print layout');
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

      final supportDirectory = await getApplicationSupportDirectory();
      final logoFile = File('${supportDirectory.path}/barcode_label_logo.png');
      final logoExisted = await logoFile.exists();
      final oldLogo = logoExisted ? await logoFile.readAsBytes() : null;
      addTearDown(() async {
        if (oldLogo != null) {
          await logoFile.writeAsBytes(oldLogo, flush: true);
        } else if (await logoFile.exists()) {
          await logoFile.delete();
        }
      });
      final bundledLogo = (await rootBundle.load(
        'assets/branding/ventio_symbol_transparent.png',
      )).buffer.asUint8List();
      await Directory(supportDirectory.path).create(recursive: true);
      await logoFile.writeAsBytes(bundledLogo, flush: true);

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
      final tr = AppLocalizations.of(tester.element(find.byType(AlertDialog).last));
      await tester.tap(find.byTooltip(tr.text('barcode_remove_logo')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byType(SwitchListTile));
      await tester.pump(const Duration(milliseconds: 100));
      final dialog = find.byType(AlertDialog).last;
      await tester.tap(find.descendant(of: dialog, matching: find.text('Print')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(platform.dispatchCount, 1);
      expect(platform.documents, hasLength(1));
      expect(String.fromCharCodes(platform.documents.single.take(5)), '%PDF-');
      expect(await logoFile.exists(), isFalse);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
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
      expect(prefs.getString('barcode_label_logo_base64'), isNull);
    },
  );

  testWidgets(
    'late barcode settings persist fault restores durable preimages and allows retry',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final previous = PrintingPlatform.instance;
      final platform = _AcceptingPrintingPlatform();
      PrintingPlatform.instance = platform;
      addTearDown(() => PrintingPlatform.instance = previous);
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'r18-w2-barcode-options-rollback',
        code: 'R18-W2-BARCODE-ROLLBACK',
        name: 'R18 W2 Barcode Rollback',
        stock: 0,
      ).copyWith(barcode: 'R18W2BARCODEROLLBACK');
      await store.catalog.addOrUpdateProduct(product);

      final supportDirectory = await getApplicationSupportDirectory();
      final logoFile = File('${supportDirectory.path}/barcode_label_logo.png');
      final existed = await logoFile.exists();
      final priorDiskLogo = existed ? await logoFile.readAsBytes() : null;
      addTearDown(() async {
        if (priorDiskLogo != null) {
          await logoFile.writeAsBytes(priorDiskLogo, flush: true);
        } else if (await logoFile.exists()) {
          await logoFile.delete();
        }
      });
      final priorLogo = (await rootBundle.load(
        'assets/branding/ventio_symbol_transparent.png',
      )).buffer.asUint8List();
      await Directory(supportDirectory.path).create(recursive: true);
      await logoFile.writeAsBytes(priorLogo, flush: true);

      final prefs = await SharedPreferences.getInstance();
      const priorOptions = <String, Object>{
        'barcode_label_production_date': '2025-03-04',
        'barcode_label_margin_mm': 4.0,
        'barcode_label_font_size': 9.5,
        'barcode_label_height': 16.0,
        'barcode_label_width': 51.0,
        'barcode_label_logo_width': 24.0,
        'barcode_label_element_offsets': '{"name":{"dx":1.5,"dy":2.5}}',
        'barcode_label_expiry_date': '2026-03-04',
        'barcode_label_weight': 'OLD-WEIGHT',
        'barcode_label_show_price': false,
        'barcode_label_logo_base64': 'T0xEX0xPR08=',
      };
      for (final entry in priorOptions.entries) {
        final value = entry.value;
        if (value is String) {
          await prefs.setString(entry.key, value);
        } else if (value is double) {
          await prefs.setDouble(entry.key, value);
        } else {
          await prefs.setBool(entry.key, value as bool);
        }
      }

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

      var failAfterPersist = true;
      BarcodeLabelsPage.afterLabelOptionsPersistForTesting = () async {
        if (failAfterPersist) {
          failAfterPersist = false;
          throw StateError('controlled late settings write fault');
        }
      };
      addTearDown(() {
        BarcodeLabelsPage.afterLabelOptionsPersistForTesting = null;
      });

      Future<void> openOptionsAndChange() async {
        await tester.tap(find.text('Print barcodes (1)'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        final tr = AppLocalizations.of(tester.element(find.byType(AlertDialog).last));
        await tester.tap(find.byTooltip(tr.text('barcode_remove_logo')));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byType(SwitchListTile));
        await tester.pump(const Duration(milliseconds: 50));
        final dialog = find.byType(AlertDialog).last;
        await tester.tap(find.descendant(of: dialog, matching: find.text('Print')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await openOptionsAndChange();
      expect(platform.dispatchCount, 0,
          reason: 'the save fault occurs before external print dispatch');
      expect(tester.takeException(), isA<StateError>());
      await prefs.reload();
      for (final entry in priorOptions.entries) {
        expect(prefs.get(entry.key), entry.value, reason: entry.key);
      }
      expect(await logoFile.readAsBytes(), priorLogo,
          reason: 'the disk logo is restored from its durable preimage');

      await openOptionsAndChange();
      expect(platform.dispatchCount, 1,
          reason: 'retry after the definite save failure reaches the print adapter');
      await prefs.reload();
      expect(prefs.getBool('barcode_label_show_price'), isTrue);
      expect(prefs.getString('barcode_label_logo_base64'), isNull);
      expect(await logoFile.exists(), isFalse);
    },
  );

  testWidgets(
    'barcode label route reads logo and readbacks PDF and preferences',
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
        id: 'r17-a02-barcode-physical-io',
        code: 'R17-A02-BARCODE-IO',
        name: 'R17 A02 Barcode I O',
        stock: 0,
      ).copyWith(barcode: 'R17A02PHYSICAL');
      await store.catalog.addOrUpdateProduct(product);

      final supportDirectory = await getApplicationSupportDirectory();
      final logoFile = File('${supportDirectory.path}/barcode_label_logo.png');
      final logoExisted = await logoFile.exists();
      final oldLogo = logoExisted ? await logoFile.readAsBytes() : null;
      addTearDown(() async {
        if (oldLogo != null) {
          await logoFile.writeAsBytes(oldLogo, flush: true);
        } else if (await logoFile.exists()) {
          await logoFile.delete();
        }
      });
      final logoData = await rootBundle.load(
        'assets/branding/ventio_symbol_transparent.png',
      );
      await Directory(supportDirectory.path).create(recursive: true);
      await logoFile.writeAsBytes(
        Uint8List.view(
          logoData.buffer,
          logoData.offsetInBytes,
          logoData.lengthInBytes,
        ),
        flush: true,
      );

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
      final tr = AppLocalizations.of(tester.element(find.byType(AlertDialog).last));
      await tester.tap(find.byTooltip(tr.text('barcode_remove_logo')));
      await tester.pump(const Duration(milliseconds: 100));
      final dialog = find.byType(AlertDialog).last;
      await tester.tap(find.descendant(of: dialog, matching: find.text('Print')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(platform.dispatchCount, 1);
      expect(platform.documents, hasLength(1));
      expect(String.fromCharCodes(platform.documents.single.take(5)), '%PDF-');
      expect(await logoFile.exists(), isFalse);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      expect(prefs.getKeys(), contains('barcode_label_production_date'));
      expect(prefs.getString('barcode_label_logo_base64'), isNull);
    },
  );

  testWidgets(
    'fresh barcode label route reloads saved fields and logo from storage',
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
        id: 'r17-a02-barcode-restart',
        code: 'R17-A02-BARCODE-RESTART',
        name: 'R17 A02 Barcode Restart',
        stock: 0,
      ).copyWith(barcode: 'R17A02RESTART');
      await store.catalog.addOrUpdateProduct(product);

      final supportDirectory = await getApplicationSupportDirectory();
      final logoFile = File('${supportDirectory.path}/barcode_label_logo.png');
      final logoExisted = await logoFile.exists();
      final oldLogo = logoExisted ? await logoFile.readAsBytes() : null;
      addTearDown(() async {
        if (oldLogo != null) {
          await logoFile.writeAsBytes(oldLogo, flush: true);
        } else if (await logoFile.exists()) {
          await logoFile.delete();
        }
      });
      final logoData = await rootBundle.load(
        'assets/branding/ventio_symbol_transparent.png',
      );
      await Directory(supportDirectory.path).create(recursive: true);
      await logoFile.writeAsBytes(
        Uint8List.view(
          logoData.buffer,
          logoData.offsetInBytes,
          logoData.lengthInBytes,
        ),
        flush: true,
      );

      Future<void> openLabelPage() async {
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
      }

      await openLabelPage();
      final weightField = find.byType(TextField).last;
      await tester.enterText(weightField, '12 kg');
      await tester.tap(find.byType(SwitchListTile));
      await tester.pump(const Duration(milliseconds: 100));
      final firstDialog = find.byType(AlertDialog).last;
      await tester.tap(
        find.descendant(of: firstDialog, matching: find.text('Print')),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(platform.dispatchCount, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await (await SharedPreferences.getInstance()).reload();
      await openLabelPage();
      final tr = AppLocalizations.of(tester.element(find.byType(AlertDialog).last));
      expect(find.byTooltip(tr.text('barcode_remove_logo')), findsOneWidget);
      expect(find.byType(SwitchListTile), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        true,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).last).controller?.text,
        '12 kg',
      );
      expect(platform.dispatchCount, 1);
    },
  );

  testWidgets(
    'barcode print cancellation allows a new explicit print action',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final previous = PrintingPlatform.instance;
      final platform = _SequencedPrintingPlatform();
      PrintingPlatform.instance = platform;
      addTearDown(() => PrintingPlatform.instance = previous);

      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'r17-a02-barcode-reprint',
        code: 'R17-A02-BARCODE-REPRINT',
        name: 'R17 A02 Barcode Reprint',
        stock: 0,
      ).copyWith(barcode: 'R17A02REPRINT');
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

      Future<void> explicitPrintAction() async {
        await tester.tap(find.text('Print barcodes (1)'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        final acceptedReplay = find.text('Print labels again?');
        if (acceptedReplay.evaluate().isNotEmpty) {
          await tester.tap(find.text('Print again'));
          await tester.pumpAndSettle(const Duration(milliseconds: 100));
          return;
        }
        final dialog = find.byType(AlertDialog).last;
        await tester.tap(
          find.descendant(of: dialog, matching: find.text('Print')),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await explicitPrintAction();
      expect(platform.documents, hasLength(1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(platform.documents, hasLength(1));

      // The canceled platform request does not trigger an automatic replay.
      // A later complete button-and-confirm sequence is a separate user action.
      await explicitPrintAction();
      expect(platform.documents, hasLength(2));
      await tester.pump(const Duration(milliseconds: 100));
      expect(platform.documents, hasLength(2));

      // A new complete user action is an explicit reprint intent.
      await explicitPrintAction();
      expect(platform.documents, hasLength(3));
    },
  );

  testWidgets(
    'unknown barcode print outcome asks before another dispatch',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final previous = PrintingPlatform.instance;
      final platform = _ErrorOncePrintingPlatform();
      PrintingPlatform.instance = platform;
      addTearDown(() => PrintingPlatform.instance = previous);

      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'r17-a02-barcode-unknown-outcome',
        code: 'R17-A02-BARCODE-UNKNOWN',
        name: 'R17 A02 Barcode Unknown Outcome',
        stock: 0,
      ).copyWith(barcode: 'R17A02UNKNOWN');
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

      Future<void> confirmPrint() async {
        await tester.tap(find.text('Print barcodes (1)'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        final dialog = find.byType(AlertDialog).last;
        await tester.tap(
          find.descendant(of: dialog, matching: find.text('Print')),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await confirmPrint();
      expect(platform.attempts, 1);
      final tr = AppLocalizations.of(tester.element(find.byType(AlertDialog).last));
      expect(find.text(tr.text('barcode_print_outcome_unknown')), findsOneWidget);
      expect(platform.attempts, 1);

      await tester.tap(find.text(tr.text('cancel')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(platform.attempts, 1);

      // A later, complete print action is explicit; no hidden replay follows
      // the unknown outcome or the user's choice to close its warning.
      await confirmPrint();
      expect(platform.attempts, 2);
      await tester.pump(const Duration(milliseconds: 100));
      expect(platform.attempts, 2);
    },
  );

  testWidgets(
    'barcode layout failure reports no document sent without retry prompt',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final previous = PrintingPlatform.instance;
      final platform = _BeforeLayoutFailurePrintingPlatform();
      PrintingPlatform.instance = platform;
      addTearDown(() => PrintingPlatform.instance = previous);

      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'r17-a02-barcode-before-layout-failure',
        code: 'R17-A02-BARCODE-BEFORE-LAYOUT',
        name: 'R17 A02 Barcode Before Layout',
        stock: 0,
      ).copyWith(barcode: 'R17A02BEFORELAYOUT');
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
      final settings = find.byType(AlertDialog).last;
      await tester.tap(
        find.descendant(of: settings, matching: find.text('Print')),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final tr = AppLocalizations.of(tester.element(find.byType(Scaffold)));
      expect(platform.attempts, 1);
      expect(
        find.text(tr.text('barcode_print_failed_before_dispatch')),
        findsOneWidget,
      );
      expect(find.text(tr.text('barcode_print_outcome_unknown')), findsNothing);
    },
  );

  testWidgets(
    'failed later barcode generation leaves product and outbox preimages intact',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final first = support.phase5Product(
        id: 'r17-a02-barcode-batch-first',
        code: 'R17-A02-BARCODE-FIRST',
        name: 'R17 A02 Barcode First',
        stock: 0,
      );
      final second = support.phase5Product(
        id: 'r17-a02-barcode-batch-second',
        code: 'R17-A02-BARCODE-SECOND',
        name: 'R17 A02 Barcode Second',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(first);
      await store.catalog.addOrUpdateProduct(second);

      Future<List<String>> readEvents() async {
        final rows = await db.customSelect(
          '''
          SELECT id, entity_id, operation, payload_json
          FROM sync_events
          WHERE entity_type = 'product' AND entity_id IN (?, ?)
          ORDER BY entity_id, sequence, id
          ''',
          variables: <Variable<Object>>[
            Variable<String>(first.id),
            Variable<String>(second.id),
          ],
        ).get();
        return rows
            .map((row) =>
                '${row.read<String>('id')}|${row.read<String>('entity_id')}|'
                '${row.read<String>('operation')}|'
                '${row.read<String>('payload_json')}')
            .toList(growable: false);
      }

      Future<List<String>> readQueue() async {
        final rows = await db.customSelect(
          '''
          SELECT e.entity_id, e.operation, q.change_id, q.target, q.status
          FROM sync_queue q
          JOIN sync_events e ON e.id = q.change_id
          WHERE e.entity_type = 'product' AND e.entity_id IN (?, ?)
          ORDER BY e.entity_id, e.sequence, q.target
          ''',
          variables: <Variable<Object>>[
            Variable<String>(first.id),
            Variable<String>(second.id),
          ],
        ).get();
        return rows
            .map((row) =>
                '${row.read<String>('entity_id')}|'
                '${row.read<String>('operation')}|'
                '${row.read<String>('change_id')}|'
                '${row.read<String>('target')}|'
                '${row.read<String>('status')}')
            .toList(growable: false);
      }

      final eventsBefore = await readEvents();
      final queueBefore = await readQueue();
      final triggerName = 'r17_a02_second_barcode_write_failure';
      await db.customStatement('''
        CREATE TEMP TRIGGER $triggerName
        BEFORE INSERT ON products
        WHEN NEW.id = '${second.id}' AND NEW.barcode <> ''
        BEGIN SELECT RAISE(ABORT, 'R17 injected second barcode write failure'); END
        ''');
      addTearDown(() => db.customStatement('DROP TRIGGER IF EXISTS $triggerName'));

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en')],
        home: Scaffold(body: BarcodeLabelsPage(store: store)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate Missing Automatically'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      final error = tester.takeException();
      expect(error, isNotNull);
      expect(error.toString(), contains('R17 injected second barcode write failure'));

      expect(store.catalog.productById(first.id)?.barcode, isEmpty);
      expect(store.catalog.productById(second.id)?.barcode, isEmpty);
      final durable = await BusinessSqliteStore.readProducts(db);
      expect(durable.singleWhere((item) => item.id == first.id).barcode, isEmpty);
      expect(durable.singleWhere((item) => item.id == second.id).barcode, isEmpty);
      expect(await readEvents(), eventsBefore);
      expect(await readQueue(), queueBefore);
      final queued = await db.customSelect(
        '''
        SELECT entity_id, operation, payload_json
        FROM pending_sync_changes
        WHERE entity_type = 'product' AND entity_id IN (?, ?)
        ORDER BY entity_id, sequence, id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(first.id),
          Variable<String>(second.id),
        ],
      ).get();
      expect(queued, hasLength(2));
      expect(
        queued.map((row) => row.read<String>('operation')),
        everyElement('create'),
      );
      expect(
        queued.map((row) =>
            (jsonDecode(row.read<String>('payload_json'))
                as Map<String, dynamic>)['barcode']),
        everyElement(isEmpty),
      );

      await db.customStatement('DROP TRIGGER IF EXISTS $triggerName');
      await tester.tap(find.text('Generate Missing Automatically'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final firstBarcode = store.catalog.productById(first.id)?.barcode ?? '';
      final secondBarcode = store.catalog.productById(second.id)?.barcode ?? '';
      expect(firstBarcode, isNotEmpty);
      expect(secondBarcode, isNotEmpty);
      expect(firstBarcode, isNot(secondBarcode));
      final retriedDurable = await BusinessSqliteStore.readProducts(db);
      expect(
        retriedDurable.singleWhere((item) => item.id == first.id).barcode,
        firstBarcode,
      );
      expect(
        retriedDurable.singleWhere((item) => item.id == second.id).barcode,
        secondBarcode,
      );
      final eventsAfterRetry = await readEvents();
      expect(eventsAfterRetry, hasLength(eventsBefore.length + 2));
      expect(
        eventsAfterRetry.where((event) => event.contains('|update|')),
        hasLength(2),
      );
      expect(
        eventsAfterRetry.where(
          (event) => event.contains('|${first.id}|update|'),
        ),
        hasLength(1),
      );
      expect(
        eventsAfterRetry.where(
          (event) => event.contains('|${second.id}|update|'),
        ),
        hasLength(1),
      );
      expect(
        eventsAfterRetry.where((event) => event.contains('|create|')),
        hasLength(2),
      );
      final queuedAfterRetry = await db.customSelect(
        '''
        SELECT entity_id, operation, payload_json
        FROM pending_sync_changes
        WHERE entity_type = 'product' AND entity_id IN (?, ?)
        ORDER BY entity_id, sequence, id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(first.id),
          Variable<String>(second.id),
        ],
      ).get();
      expect(queuedAfterRetry, hasLength(4));
      expect(
        queuedAfterRetry.where((row) => row.read<String>('operation') == 'update'),
        hasLength(2),
      );
      expect(
        queuedAfterRetry.where((row) =>
            row.read<String>('entity_id') == first.id &&
            row.read<String>('operation') == 'update'),
        hasLength(1),
      );
      expect(
        queuedAfterRetry.where((row) =>
            row.read<String>('entity_id') == second.id &&
            row.read<String>('operation') == 'update'),
        hasLength(1),
      );
      final queuedUpdates = await db.customSelect(
        '''
        SELECT e.id, e.entity_id, e.is_synced, COUNT(q.id) AS queue_count
        FROM sync_events e
        LEFT JOIN sync_queue q ON q.change_id = e.id
        WHERE e.entity_type = 'product'
          AND e.operation = 'update'
          AND e.entity_id IN (?, ?)
        GROUP BY e.id, e.entity_id, e.is_synced
        ORDER BY e.entity_id, e.sequence
        ''',
        variables: <Variable<Object>>[
          Variable<String>(first.id),
          Variable<String>(second.id),
        ],
      ).get();
      expect(queuedUpdates, hasLength(2));
      for (final row in queuedUpdates) {
        expect(
          row.read<int>('queue_count'),
          row.read<int>('is_synced') == 1 ? 0 : 1,
        );
      }
    },
  );
}
