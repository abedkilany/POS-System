import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;


class _InvoicePrintCapture extends PrintingPlatform {
  String? name;
  Uint8List? document;
  bool fail = false;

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
    this.name = name;
    if (fail) throw StateError('printer disconnected');
    document = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only invoice print dispatch is observed.');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'sales viewer without print permission cannot print the selected invoice',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-invoice-permission-product',
          code: 'M01-W2-INVOICE-PERMISSION',
          name: 'M01 W2 invoice permission product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-invoice-permission-supplier',
        supplierName: 'M01 W2 invoice permission supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'm01-w2-invoice-permission-product',
            productName: 'M01 W2 invoice permission product',
            quantity: 2,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 W2 invoice permission customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w2-invoice-permission-product',
            productName: 'M01 W2 invoice permission product',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );

      const actorId = 'm01-w2-sales-viewer-no-print';
      const grants = <AppPermission>{AppPermission.salesView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 sales viewer',
          username: actorId,
          roleId: 'm01-w2-sales-viewer-no-print-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 sales viewer without print',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewSales, isTrue);
      expect(store.security.hasPermission(AppPermission.salesPrint), isFalse);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: SalesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final invoice = find.text(sale.invoiceNo);
      expect(invoice, findsOneWidget);
      await tester.tap(invoice);
      await tester.pumpAndSettle();
      final printButton = find.widgetWithText(
        OutlinedButton,
        tr.text('print_invoice'),
      );
      expect(printButton, findsOneWidget);
      expect(tester.widget<OutlinedButton>(printButton).onPressed, isNull);
    },
  );


  testWidgets(
    'AUD-T01C-M01-W2-SAL005-PERMISSION sales viewer cannot edit posted invoice',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-invoice-permission-product',
          code: 'M01-W2-INVOICE-PERMISSION',
          name: 'M01 W2 invoice permission product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-invoice-permission-supplier',
        supplierName: 'M01 W2 invoice permission supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'm01-w2-invoice-permission-product',
            productName: 'M01 W2 invoice permission product',
            quantity: 2,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 W2 invoice permission customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w2-invoice-permission-product',
            productName: 'M01 W2 invoice permission product',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );

      const actorId = 'm01-w2-sales-viewer-no-print';
      const grants = <AppPermission>{AppPermission.salesView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 sales viewer',
          username: actorId,
          roleId: 'm01-w2-sales-viewer-no-print-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 sales viewer without print',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewSales, isTrue);
      expect(store.security.hasPermission(AppPermission.salesEdit), isFalse);

      expect(store.security.hasPermission(AppPermission.salesEdit), isFalse);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: SalesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final invoice = find.text(sale.invoiceNo);
      expect(invoice, findsOneWidget);
      await tester.tap(invoice);
      await tester.pumpAndSettle();
      final printButton = find.widgetWithText(
        OutlinedButton,
        tr.text('edit_sale'),
      );
      expect(printButton, findsOneWidget);
      expect(tester.widget<OutlinedButton>(printButton).onPressed, isNull);
    },
  );

  testWidgets(
    'AUD-T01C-M01-W2-SAL013-NORMAL owner invoice print dispatches PDF',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-invoice-permission-product',
          code: 'M01-W2-INVOICE-PERMISSION',
          name: 'M01 W2 invoice permission product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-invoice-permission-supplier',
        supplierName: 'M01 W2 invoice permission supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'm01-w2-invoice-permission-product',
            productName: 'M01 W2 invoice permission product',
            quantity: 2,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 W2 invoice permission customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w2-invoice-permission-product',
            productName: 'M01 W2 invoice permission product',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );

      const actorId = 'm01-w2-sales-viewer-no-print';
      const grants = <AppPermission>{AppPermission.salesView, AppPermission.salesPrint};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 sales viewer',
          username: actorId,
          roleId: 'm01-w2-sales-viewer-no-print-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 sales viewer with print',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewSales, isTrue);
      expect(store.security.hasPermission(AppPermission.salesPrint), isTrue);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: SalesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final invoice = find.text(sale.invoiceNo);
      expect(invoice, findsOneWidget);
      await tester.tap(invoice);
      await tester.pumpAndSettle();
      final printButton = find.widgetWithText(
        OutlinedButton,
        tr.text('print_invoice'),
      );
      expect(printButton, findsOneWidget);
      expect(tester.widget<OutlinedButton>(printButton).onPressed, isNotNull);
      final capture = _InvoicePrintCapture();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = capture;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);
      await tester.tap(printButton);
      await tester.pumpAndSettle();
      expect(capture.name, sale.invoiceNo);
      expect(capture.document, isNotNull);
      expect(String.fromCharCodes(capture.document!), startsWith('%PDF-'));

      capture.fail = true;
      await tester.tap(printButton);
      await tester.pumpAndSettle();
      expect(find.textContaining('printer disconnected'), findsOneWidget);
      final persistedSale = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, invoice_no FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(persistedSale.read<String>('id'), sale.id);
      expect(persistedSale.read<String>('invoice_no'), sale.invoiceNo);
    },
  );

  testWidgets(
    'AUD-T01C-M01-W2-SAL020-NORMAL owner credit note print dispatches PDF',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-invoice-permission-product',
          code: 'M01-W2-INVOICE-PERMISSION',
          name: 'M01 W2 invoice permission product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-invoice-permission-supplier',
        supplierName: 'M01 W2 invoice permission supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'm01-w2-invoice-permission-product',
            productName: 'M01 W2 invoice permission product',
            quantity: 2,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 W2 invoice permission customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w2-invoice-permission-product',
            productName: 'M01 W2 invoice permission product',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );

      const actorId = 'm01-w2-credit-note-printer';
      const grants = <AppPermission>{AppPermission.salesView, AppPermission.salesPrint, AppPermission.salesCancel};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 sales viewer',
          username: actorId,
          roleId: 'm01-w2-credit-note-printer-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 credit note printer',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewSales, isTrue);
      expect(store.security.hasPermission(AppPermission.salesPrint), isTrue);
      expect(store.security.hasPermission(AppPermission.salesCancel), isTrue);
      final creditNote = await store.commerce.returnSale(sale.id);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: SalesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final invoice = find.text(creditNote.creditNoteNo);
      expect(invoice, findsOneWidget);
      await tester.tap(invoice);
      await tester.pumpAndSettle();
      final printButton = find.widgetWithText(
        OutlinedButton,
        tr.text('print_invoice'),
      );
      expect(printButton, findsOneWidget);
      expect(tester.widget<OutlinedButton>(printButton).onPressed, isNotNull);
      final capture = _InvoicePrintCapture();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = capture;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);
      await tester.tap(printButton);
      await tester.pumpAndSettle();
      expect(capture.name, creditNote.creditNoteNo);
      expect(capture.document, isNotNull);
      expect(String.fromCharCodes(capture.document!), startsWith('%PDF-'));
      capture.fail = true;
      await tester.tap(printButton);
      await tester.pumpAndSettle();
      expect(find.textContaining('printer disconnected'), findsOneWidget);
      final persistedNotes = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT value FROM settings WHERE key = 'credit_notes_v1'
        UNION ALL
        SELECT value FROM local_key_values WHERE key = 'credit_notes_v1'
        LIMIT 1
        ''',
      ).getSingle();
      expect(persistedNotes.read<String>('value'), contains(creditNote.id));

    },
  );

  testWidgets(
    'AUD-T01C-M01-W2-SAL020-PERMISSION credit note viewer without print grant cannot print return',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-credit-note-permission-product',
          code: 'M01-W2-CREDIT-NOTE-PERMISSION',
          name: 'M01 W2 credit note permission product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-credit-note-permission-supplier',
        supplierName: 'M01 W2 credit note permission supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'm01-w2-credit-note-permission-product',
            productName: 'M01 W2 credit note permission product',
            quantity: 2,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 W2 credit note permission customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w2-credit-note-permission-product',
            productName: 'M01 W2 credit note permission product',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );
      final creditNote = await store.commerce.returnSale(sale.id);

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-credit-note-viewer-no-print',
          fullName: 'M01 W2 credit note viewer',
          username: 'm01-w2-credit-note-viewer-no-print',
          roleId: 'm01-w2-credit-note-viewer-no-print-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 credit note viewer without print',
        permissions: const <AppPermission>{
          AppPermission.salesView,
          AppPermission.salesCancel,
        },
        rememberLogin: false,
      );
      expect(store.security.canViewSales, isTrue);
      expect(store.security.hasPermission(AppPermission.salesPrint), isFalse);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: SalesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final noteRow = find.text(creditNote.creditNoteNo);
      expect(noteRow, findsOneWidget);
      await tester.tap(noteRow);
      await tester.pumpAndSettle();

      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(find.widgetWithText(OutlinedButton, tr.text('print_invoice')),
          findsNothing);
      final persistedNote = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT value FROM settings WHERE key = 'credit_notes_v1'
        UNION ALL
        SELECT value FROM local_key_values WHERE key = 'credit_notes_v1'
        LIMIT 1
        ''',
      ).getSingle();
      expect(persistedNote.read<String>('value'), contains(creditNote.id));
    },
  );

}
