import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/tax_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'helpers/runtime_audit_pdf_text.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

class _InvoicePagePrintCapture extends PrintingPlatform {
  int dispatches = 0;
  Uint8List? bytes;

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
    dispatches++;
    bytes = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<AppStore> _openInvoiceShareFixture() async {
  final store = await support.readyPhase5SqliteStore();
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'r17-w2-12-export-user',
      fullName: 'Invoice Exporter',
      username: 'r17-exporter',
      passwordHash: '',
      roleId: 'r17-w2-12-export-role',
      extraPermissions: <String>{AppPermission.salesView, AppPermission.salesExport},
    ),
    currentRole: 'Invoice exporter',
    permissions: const <String>{
      AppPermission.salesView,
      AppPermission.salesExport,
      AppPermission.salesCreate,
      AppPermission.salesPrint,
      AppPermission.accountingManage,
    },
    rememberLogin: false,
  );
  await store.accounting.updateTaxConfiguration(
    profiles: const <TaxProfile>[
      TaxProfile(
        id: TaxProfile.standardId,
        code: 'VAT',
        name: 'Standard VAT',
        ratePercent: 10,
      ),
      TaxProfile.zeroRated,
      TaxProfile.exempt,
    ],
    defaultTaxProfileId: TaxProfile.standardId,
  );
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'r17-w2-12-share-product',
    code: 'R17-SHARE',
    name: 'Share Retry Fixture',
    stock: 0,
    price: 10,
    cost: 4,
  ).copyWith(taxProfileId: TaxProfile.standardId));
  await store.commerce.createPurchase(
    supplierId: 'r17-w2-12-supplier',
    supplierName: 'Retry Fixture Supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: 'r17-w2-12-share-product',
        productName: 'Share Retry Fixture هاتف',
        quantity: 4,
        unitCost: 4,
      ),
    ],
  );
  await store.commerce.createSale(
    customerId: 'r17-w2-12-customer',
    customerName: 'Share Retry Customer',
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <SaleItem>[
      SaleItem(
        productId: 'r17-w2-12-share-product',
        productName: 'Share Retry Fixture هاتف',
        quantity: 2,
        unitPrice: 10,
      ),
    ],
    discount: 1.25,
  );
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('SAL-019 mounted share coalesces, reshares fresh, and decodes invoice values',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late AppStore store;
    late Sale sale;
    await tester.runAsync(() async {
      store = await _openInvoiceShareFixture();
      sale = (await LocalDatabaseService.getSalesFromSqlite())!.single;
    });
    final salesBefore = await tester.runAsync(LocalDatabaseService.getSalesFromSqlite);
    final beforeSale = salesBefore!.single;

    final firstShare = Completer<bool>();
    final sharedFiles = <Map<String, Object?>>[];
    const channel = MethodChannel('net.nfet.printing');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'sharePdf') return null;
      sharedFiles.add(Map<String, Object?>.from(call.arguments as Map));
      if (sharedFiles.length == 1) return firstShare.future;
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      if (!firstShare.isCompleted) firstShare.complete(true);
    });

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text(tr.text('recent_invoices')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(sale.invoiceNo));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final shareButton = find.widgetWithText(OutlinedButton, tr.text('share_pdf'));
    expect(shareButton, findsOneWidget);

    Future<void> waitForDispatchCount(int count) async {
      for (var frame = 0; frame < 30 && sharedFiles.length < count; frame += 1) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    await tester.tap(shareButton);
    await waitForDispatchCount(1);
    expect(sharedFiles, hasLength(1));
    await tester.tap(shareButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(sharedFiles, hasLength(1));

    firstShare.complete(true);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    await tester.tap(shareButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Share invoice again?'), findsOneWidget);
    expect(sharedFiles, hasLength(1),
        reason: 'the accepted same intent stays suppressed until explicit confirmation');
    await tester.tap(find.text('Share again'));
    await waitForDispatchCount(2);
    expect(sharedFiles, hasLength(2));
    expect(sharedFiles.every((file) => file['name'] == '${sale.invoiceNo}.pdf'), isTrue);
    for (final sharedFile in sharedFiles) {
      final bytes = sharedFile['bytes'];
      expect(bytes, isA<Uint8List>());
      final sharedText = decodeRuntimeAuditPdfText(bytes as Uint8List)
          .replaceAll(RegExp(r'\s+'), ' ');
      expect(sharedText, contains('Share Retry Fixture هاتف'));
      expect(sharedText, contains(r'$ 20.00'));
      expect(sharedText, contains(r'$ 1.25'));
      expect(sharedText, contains(r'$ 17.05'));
      expect(sharedText, contains(r'$ 1.70'));
      expect(sharedText, contains(r'$ 18.75'));
      expect(sharedText, contains('VAT'));
      expect(sharedText, contains('USD'));
    }

    final salesAfter = await tester.runAsync(LocalDatabaseService.getSalesFromSqlite);
    final afterSale = salesAfter!.single;
    expect(afterSale.id, beforeSale.id);
    expect(afterSale.invoiceNo, beforeSale.invoiceNo);
    expect(afterSale.total, beforeSale.total);
    expect(afterSale.items.length, beforeSale.items.length);
  });

  testWidgets('SAL-013 mounted invoice print PDF decodes the selected sale totals',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late AppStore store;
    late Sale sale;
    await tester.runAsync(() async {
      store = await _openInvoiceShareFixture();
      sale = (await LocalDatabaseService.getSalesFromSqlite())!.single;
    });
    final printPlatform = _InvoicePagePrintCapture();
    final previousPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = printPlatform;
    addTearDown(() => PrintingPlatform.instance = previousPlatform);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text(tr.text('recent_invoices')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(sale.invoiceNo));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(OutlinedButton, tr.text('print_invoice')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(printPlatform.dispatches, 1);
    expect(printPlatform.bytes, isNotNull);
    expect(String.fromCharCodes(printPlatform.bytes!.take(5)), '%PDF-');
    final text = decodeRuntimeAuditPdfText(printPlatform.bytes!);
    expect(text, contains('Share Retry Fixture هاتف'));
    expect(text, contains(r'$ 20.00'));
    expect(text, contains(r'$ 1.25'));
    expect(text, contains(r'$ 17.05'));
    expect(text, contains(r'$ 1.70'));
    expect(text, contains(r'$ 18.75'));
    expect(text, contains('VAT'));
    expect(sale.taxAmount, 1.70);
    expect(sale.taxableAmount, 17.05);
  });

  testWidgets('SAL-019 mounted share retries rejected and gates unknown behind fresh intent',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late AppStore store;
    late Sale sale;
    await tester.runAsync(() async {
      store = await _openInvoiceShareFixture();
      sale = (await LocalDatabaseService.getSalesFromSqlite())!.single;
    });
    var shareCalls = 0;
    const channel = MethodChannel('net.nfet.printing');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'sharePdf') return null;
      shareCalls++;
      if (shareCalls == 1) return false; // definite OS pre-dispatch rejection
      if (shareCalls == 2) {
        throw PlatformException(code: 'share-result-lost');
      }
      return true;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text(tr.text('recent_invoices')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(sale.invoiceNo));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final shareButton = find.widgetWithText(OutlinedButton, tr.text('share_pdf'));

    await tester.tap(shareButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(shareCalls, 1);
    expect(tester.takeException(), isA<StateError>(),
        reason: 'the mounted caller propagates a definite rejected share');

    await tester.tap(shareButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(shareCalls, 2,
        reason: 'a definite rejection removes the receipt and permits same-intent retry');
    expect(find.text(tr.text('print_outcome_unknown')), findsOneWidget);
    await tester.tap(find.text(tr.text('cancel')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(shareCalls, 2,
        reason: 'unknown result does not automatically dispatch a duplicate');

    await tester.tap(shareButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(shareCalls, 2,
        reason: 'unknown same-intent replay stays suppressed after remounting the action');
    await tester.tap(find.text(tr.text('print_again')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(shareCalls, 3,
        reason: 'explicit confirmation sends a fresh share intent');
  });
}
