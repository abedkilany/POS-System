import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/print_intent_receipt_service.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/features/products/products_page.dart';

import 'helpers/runtime_audit_pdf_text.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;
import 'runtime_audit_t01c_m03_fixture.dart' as m03;

class _PriceListPrintCapture extends PrintingPlatform {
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
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PRD-023 accepted label intent survives preference cache and SQLite reopen', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      't01c-prd023-print-receipt-',
    );
    addTearDown(() => tempDirectory.delete(recursive: true));
    final databaseFile = File('${tempDirectory.path}/business.sqlite');
    final firstFixture = await m03.M03Fixture.open(file: databaseFile);
    const scope = <String, String>{
      'storeId': 't01c-prd023-store',
      'branchId': 't01c-prd023-branch',
      'deviceId': 't01c-prd023-device',
      'actorId': 't01c-prd023-actor',
      'documentKey': 'barcode_labels',
      'action': 'print_product_labels',
      'documentId': 't01c-prd023-item',
    };
    final fingerprint = PrintIntentReceiptService.fingerprintFor(
      const <String, Object?>{'productId': 't01c-prd023-item', 'quantity': 2},
    );
    final requestId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
    );
    var sends = 0;
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: requestId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.accepted;
        },
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(sends, 1);
    await firstFixture.close();

    // Opening the same SQLite file resets the mocked preferences and all
    // in-memory service state, so only the durable receipt/intent can replay.
    final reopenedFixture = await m03.M03Fixture.open(file: databaseFile);
    final reopenedId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
    );
    expect(reopenedId, requestId);
    expect(
      PrintIntentReceiptService.isAccepted(
        scope: scope,
        requestId: reopenedId,
        fingerprint: fingerprint,
      ),
      isTrue,
    );
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: reopenedId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.accepted;
        },
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(sends, 1, reason: 'accepted same-intent replay never re-dispatches');
    await reopenedFixture.close();
    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getKeys().map(preferences.getString).whereType<String>(),
      isNot(contains(requestId)),
    );
  });

  test('PRD-023 label and price callers gate accepted replay behind fresh intent', () {
    final labels = File('lib/features/barcode/barcode_labels_page.dart')
        .readAsStringSync();
    final prices = File('lib/features/products/products_page_methods_02.dart')
        .readAsStringSync();

    for (final source in <String>[labels, prices]) {
      final acceptedCheck = source.indexOf('PrintIntentReceiptService.isAccepted(');
      final dispatch = source.indexOf('PrintIntentReceiptService.dispatch(', acceptedCheck);
      final explicitFreshIntent = source.indexOf('freshIntent = true;', acceptedCheck);
      expect(acceptedCheck, greaterThanOrEqualTo(0));
      expect(dispatch, greaterThan(acceptedCheck));
      expect(explicitFreshIntent, greaterThan(acceptedCheck));
      expect(source.substring(acceptedCheck, dispatch), contains('showDialog<bool>'));
      expect(source.substring(acceptedCheck, dispatch), contains('reprint != true'));
      expect(source.substring(acceptedCheck, dispatch), contains('continue;'));
      expect(source, contains('PrintIntentReceiptService.requestId('));
    }
  });

  test('PRD-023 price-list intent persists accepted replay and separates unknown retry', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      't01c-prd023-price-receipt-',
    );
    addTearDown(() => tempDirectory.delete(recursive: true));
    final databaseFile = File('${tempDirectory.path}/business.sqlite');
    var fixture = await m03.M03Fixture.open(file: databaseFile);
    const scope = <String, String>{
      'storeId': 't01c-prd023-store',
      'branchId': 't01c-prd023-branch',
      'deviceId': 't01c-prd023-device',
      'actorId': 't01c-prd023-actor',
      'documentKey': 'price_list',
      'action': 'print_price_list',
      'documentId': 't01c-prd023-selected-products',
    };
    final fingerprint = PrintIntentReceiptService.fingerprintFor(
      const <String, Object?>{
        'title': 'Price List',
        'fields': <String>['code', 'price'],
        'products': <String>['product-a', 'product-b'],
      },
    );
    final firstId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
    );
    var sends = 0;
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: firstId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.unknown;
        },
      ),
      PrintDispatchOutcome.unknown,
    );
    expect(sends, 1);
    final freshId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
      freshIntent: true,
    );
    expect(freshId, isNot(firstId));
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: freshId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.accepted;
        },
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(sends, 2);
    await fixture.close();

    fixture = await m03.M03Fixture.open(file: databaseFile);
    final reopenedId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
    );
    expect(reopenedId, freshId);
    expect(
      PrintIntentReceiptService.isAccepted(
        scope: scope,
        requestId: reopenedId,
        fingerprint: fingerprint,
      ),
      isTrue,
    );
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: reopenedId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.accepted;
        },
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(sends, 2, reason: 'reopen does not replay the accepted price list');
    await fixture.close();

    final source = File('lib/features/products/products_page_methods_02.dart')
        .readAsStringSync();
    expect(source, contains('PriceListPdfService.printPriceListWithOutcome('));
    expect(source, contains("'documentKey': 'price_list'"));
    expect(source, contains("'action': 'print_price_list'"));
  });

  testWidgets('PRD-023 mounted ProductsPage price-list replay survives fixture reopen',
      (tester) async {
    m03.m03UseWideView(tester);
    final directory = await Directory.systemTemp.createTemp(
      't01c-prd023-mounted-price-list-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/business.sqlite');
    final secureStorage = <String, String>{};
    var fixture = (await tester.runAsync(() => m03.M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureStorage,
        )))!;
    await tester.runAsync(() => fixture.store.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: 't01c-prd023-mounted-item',
            code: 'PRD023-MOUNTED',
            name: 'PRD023 Mounted Price Item',
            stock: 0,
            price: 23.45,
            cost: 12,
          ),
        ));
    final initialIdentity = fixture.store.runtime.identity;
    final previousPlatform = PrintingPlatform.instance;
    final printer = _PriceListPrintCapture();
    PrintingPlatform.instance = printer;
    addTearDown(() => PrintingPlatform.instance = previousPlatform);

    Future<void> mountProducts() async {
      await tester.pumpWidget(m03.m03App(
        Scaffold(body: ProductsPage(store: fixture.store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }

    Future<void> startPriceList({required bool confirmReprint}) async {
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      await tester.tap(find.widgetWithText(OutlinedButton, tr.text('price_list')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final selectionDialog = find.byType(AlertDialog).last;
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Code'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.descendant(
        of: selectionDialog,
        matching: find.text('Apply'),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final previewDialog = find.byType(AlertDialog).last;
      await tester.tap(find.descendant(
        of: previewDialog,
        matching: find.text('Print'),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      if (confirmReprint) {
        expect(find.text('Print price list again?'), findsOneWidget);
        expect(printer.documents, hasLength(1),
            reason: 'accepted replay waits for explicit user confirmation');
        await tester.tap(find.text(tr.text('print_again')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }
    }

    await mountProducts();
    await startPriceList(confirmReprint: false);
    expect(printer.documents, hasLength(1));
    final firstArtifact = decodeRuntimeAuditPdfText(printer.documents.single);
    expect(firstArtifact, contains('PRD023 Mounted Price Item'));
    expect(firstArtifact, contains('PRD023-MOUNTED'));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.runAsync(fixture.close);

    fixture = (await tester.runAsync(() => m03.M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureStorage,
        )))!;
    expect(fixture.store.runtime.identity.storeId, initialIdentity.storeId);
    expect(fixture.store.runtime.identity.branchId, initialIdentity.branchId);
    expect(fixture.store.runtime.identity.deviceId, initialIdentity.deviceId);
    await mountProducts();
    await startPriceList(confirmReprint: true);
    expect(printer.documents, hasLength(2));
    final secondArtifact = decodeRuntimeAuditPdfText(printer.documents.last);
    expect(secondArtifact, contains('PRD023 Mounted Price Item'));
    expect(secondArtifact, contains('PRD023-MOUNTED'));
    await tester.runAsync(fixture.close);
  });

  test('PRD-023 definite price-list preflight rejection keeps same request retryable', () async {
    final fixture = await m03.M03Fixture.open();
    addTearDown(fixture.close);
    const scope = <String, String>{
      'storeId': 't01c-prd023-reject-store',
      'documentKey': 'price_list',
      'action': 'print_price_list',
      'documentId': 't01c-prd023-reject-products',
    };
    final fingerprint = PrintIntentReceiptService.fingerprintFor(
      const <String>['preflight-rejection-fixture'],
    );
    final requestId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
    );
    var sends = 0;
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: requestId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.rejected;
        },
      ),
      PrintDispatchOutcome.rejected,
    );
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: requestId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.accepted;
        },
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(sends, 2, reason: 'definite pre-dispatch rejection permits same-intent retry');
  });

  test('BAR-002 saves label settings before external print dispatch', () {
    final source = File('lib/features/barcode/barcode_labels_page.dart')
        .readAsStringSync();
    final saveOptions = source.indexOf('await _saveLastPrintOptions(options);');
    final dispatch = source.indexOf('_dispatchLabelsWithOutcomeChoice(' , saveOptions);

    expect(saveOptions, greaterThanOrEqualTo(0));
    expect(dispatch, greaterThan(saveOptions));
    final transaction = source.substring(
      source.indexOf('Future<void> _saveLastPrintOptions('),
      source.indexOf('\n  @override', source.indexOf('Future<void> _saveLastPrintOptions(')),
    );
    expect(transaction, contains('final previousValues'));
    expect(transaction, contains('final previousLogo'));
    expect(transaction, contains('catch (_)'));
    expect(transaction, contains('await prefs.setString(entry.key, previous)'));
    expect(transaction, contains('await logoFile.writeAsBytes(previousLogo, flush: true)'));
    expect(source, contains('await temporary.rename(logoFile.path)'));
    expect(source, contains('await logoFile.delete()'));
  });
}
