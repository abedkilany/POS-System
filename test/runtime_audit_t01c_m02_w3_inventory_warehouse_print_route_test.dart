import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/warehouse_inventory_pdf_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W3-INV-025-X-01 selected warehouse print receives its durable stock rows',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final selectedWarehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 selected warehouse',
        code: 'M02-W3-SELECTED',
      );
      await store.inventory.createWarehouse(
        name: 'M02 W3 other warehouse',
        code: 'M02-W3-OTHER',
      );
      final product = Product(
        id: 'm02-w3-warehouse-print-product',
        name: 'Warehouse print witness',
        code: 'M02-W3-PRINT-PRODUCT',
        price: 10,
        cost: 4,
        stock: 0,
        category: 'Audit fixtures',
      );
      await store.catalog.addOrUpdateProduct(product);
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: selectedWarehouse.id,
        quantityDelta: 7.25,
        reason: 'Persist selected warehouse report quantity',
        operationReferenceId: 'm02-w3-warehouse-print-seed',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-warehouse-print-manager',
          fullName: 'M02 W3 Warehouse Print Manager',
          username: 'm02-w3-warehouse-print-manager',
          passwordHash: '',
          roleId: 'm02-w3-warehouse-print-manager',
        ),
        currentRole: 'M02 W3 Warehouse Print Manager',
        permissions: <String>{
          AppPermission.inventoryView,
          AppPermission.inventoryWarehousesManage,
        },
        rememberLogin: false,
      );

      final previousPrinting = PrintingPlatform.instance;
      final printing = _CapturingPrintingPlatform();
      PrintingPlatform.instance = printing;
      addTearDown(() => PrintingPlatform.instance = previousPrinting);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: Scaffold(body: InventoryPage(store: store)),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(InventoryPage)));
      await tester.tap(find.text(tr.text('warehouses')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final warehouseCard = find.ancestor(
        of: find.text(selectedWarehouse.name),
        matching: find.byType(Card),
      );
      final printButton = find.descendant(
        of: warehouseCard.first,
        matching: find.byTooltip('Print warehouse inventory'),
      );
      expect(printButton, findsOneWidget);
      await tester.tap(printButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final durableQuantity = await store.inventory.warehouseStockFromSqlite(
        product.id,
        warehouseId: selectedWarehouse.id,
      );
      expect(durableQuantity, 7.25);
      expect(printing.name, 'inventory-M02-W3-SELECTED');
      expect(printing.pdfBytes, isNotNull);
      expect(
        String.fromCharCodes(printing.pdfBytes!.take(5)),
        '%PDF-',
      );
      final expectedArtifact =
          await WarehouseInventoryPdfService.buildWarehouseInventoryPdf(
        warehouse: selectedWarehouse,
        rows: <WarehouseInventoryPdfRow>[
          WarehouseInventoryPdfRow(product: product, stock: durableQuantity),
        ],
        profile: store.runtime.profile,
      );
      expect(printing.pdfBytes, equals(expectedArtifact));
    },
  );
}

class _CapturingPrintingPlatform extends PrintingPlatform {
  Uint8List? pdfBytes;
  String? name;

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String documentName,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
    bool windowsModernDialog,
  ) async {
    name = documentName;
    pdfBytes = await onLayout(format);
    return true;
  }

  @override
  Future<PrintingInfo> info() async => PrintingInfo.unavailable;

  @override
  Future<List<Printer>> listPrinters() async => <Printer>[];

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
  ) async => false;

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
  ) => const Stream<PdfRaster>.empty();
}
