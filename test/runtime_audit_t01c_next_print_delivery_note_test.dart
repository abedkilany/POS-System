import 'dart:async';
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
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/print_intent_receipt_service.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/core/services/simple_report_pdf_service.dart';
import 'package:ventio/features/sales/delivery_notes_page.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'runtime_audit_t01c_m03_fixture.dart' as m03;

class _DeliveryNotePrintObserver extends PrintingPlatform {
  int calls = 0;
  bool accepted = true;
  Object? thrown;
  Completer<void>? dispatchStarted;
  Completer<bool>? finishDispatch;
  final outputs = <Uint8List>[];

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
    calls++;
    final failure = thrown;
    if (failure != null) throw failure;
    outputs.add(await onLayout(format));
    dispatchStarted?.complete();
    final pending = finishDispatch;
    if (pending != null) return pending.future;
    return accepted;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only PDF layout dispatch is observed.');
}

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: home,
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('DLV-004 accepted replay requires an explicit fresh request', () {
    final source = File('lib/features/sales/delivery_notes_page.dart')
        .readAsStringSync();
    final acceptedCheck =
        source.indexOf('PrintIntentReceiptService.isAccepted(');
    final dispatch = source.indexOf(
      'SimpleReportPdfService.printReportWithIntent(',
      acceptedCheck,
    );
    final freshIntent = source.indexOf('freshIntent: true', acceptedCheck);

    expect(acceptedCheck, greaterThanOrEqualTo(0));
    expect(dispatch, greaterThan(acceptedCheck));
    expect(freshIntent, greaterThan(acceptedCheck));
    expect(source.substring(acceptedCheck, dispatch), contains('showDialog<bool>'));
    expect(source.substring(acceptedCheck, dispatch), contains('reprint != true'));
  });

  testWidgets(
    'DLV-004 mounted print retries known failure, surfaces unknown and permits explicit reprint',
    (tester) async {
      final fixture = await m03.m03OpenWidgetFixture(tester);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 't01c-delivery-print-product',
        code: 'T01C-DLV-PRINT',
        name: 'Delivery receipt product',
        stock: 3,
        price: 12,
        cost: 4,
      ));
      final sale = await store.commerce.createSale(
        customerName: 'Delivery receipt customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 't01c-delivery-print-product',
            productName: 'Delivery receipt product',
            quantity: 1,
            unitPrice: 12,
          ),
        ],
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      final observer = _DeliveryNotePrintObserver()..accepted = false;
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_app(DeliveryNotesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(DeliveryNotesPage)),
      );
      await tester.tap(find.text(note.deliveryNo));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Finder printButton() => find.widgetWithText(TextButton, tr.text('print'));
      observer.dispatchStarted = Completer<void>();
      observer.finishDispatch = Completer<bool>();
      await tester.tap(printButton());
      await tester.pump(const Duration(milliseconds: 100));
      await observer.dispatchStarted!.future;
      expect(tester.widget<TextButton>(printButton()).onPressed, isNull);
      await tester.tap(printButton(), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      observer.finishDispatch!.complete(false);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.textContaining('did not start printing'), findsOneWidget);

      observer.dispatchStarted = null;
      observer.finishDispatch = null;
      observer.accepted = true;
      await tester.tap(printButton());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2,
          reason: 'a known pre-dispatch rejection leaves the same request retryable');
      expect(observer.outputs, hasLength(2));
      expect(String.fromCharCodes(observer.outputs.last.take(5)), '%PDF-');

      await tester.tap(printButton());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2,
          reason: 'the accepted same intent is suppressed pending confirmation');
      expect(find.text('Print again?'), findsOneWidget);
      await tester.tap(find.text('Reprint'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 3,
          reason: 'explicit confirmation starts a new request identity');

      observer.thrown = StateError('printer response was lost');
      await tester.tap(printButton());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 3);
      expect(find.text('Print again?'), findsOneWidget);
      await tester.tap(find.text('Reprint'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 4);
      expect(find.text('Reprint'), findsOneWidget);
      observer.thrown = null;
      await tester.tap(find.text('Reprint'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 5,
          reason: 'the explicit unknown-outcome reprint gets a new request ID');

      final identity = store.runtime.identity;
      final scope = <String, String>{
        'storeId': identity.storeId,
        'branchId': identity.branchId,
        'deviceId': identity.deviceId,
        'actorId': store.security.activeUser?.id ?? identity.deviceId,
        'documentKey': 'delivery_note',
        'action': 'print_delivery_note',
        'documentId': note.id,
      };
      final fingerprint = PrintIntentReceiptService.fingerprintFor(
        <String, Object?>{'documentId': note.id, 'deliveryNo': note.deliveryNo},
      );
      final requestId = 't01c-dlv004-same-intent';
      Future<PrintDispatchOutcome> sameIntent() =>
          SimpleReportPdfService.printReportWithIntent(
            scope: scope,
            requestId: requestId,
            fingerprint: fingerprint,
            context: tester.element(find.byType(DeliveryNotesPage)),
            profile: store.runtime.profile,
            documentKey: 'delivery_note',
            title: 'Delivery note ${note.deliveryNo}',
            lines: <String>['${note.customerName}: ${note.invoiceNo}'],
          );
      expect(await sameIntent(), PrintDispatchOutcome.accepted);
      final afterFirstSameIntent = observer.calls;
      expect(await sameIntent(), PrintDispatchOutcome.accepted);
      expect(observer.calls, afterFirstSameIntent,
          reason: 'an accepted same request ID is suppressed from durable receipt');
    },
  );
}
