import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/warehouse_transfer_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _CapturedTransferPrintingPlatform extends PrintingPlatform {
  LayoutCallback? capturedLayout;
  String? capturedName;

  @override
  Future<PrintingInfo> info() async => PrintingInfo.unavailable;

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
    capturedLayout = onLayout;
    capturedName = name;
    return true;
  }

  @override
  Future<List<Printer>> listPrinters() async => const <Printer>[];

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
  ) async => true;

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
  ) async* {}
}

class _ConcurrentTransferPrintingPlatform extends PrintingPlatform {
  final Completer<void> allowReturn = Completer<void>();
  final List<LayoutCallback> callbacks = <LayoutCallback>[];
  final List<String> names = <String>[];

  @override
  Future<PrintingInfo> info() async => PrintingInfo.unavailable;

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
    callbacks.add(onLayout);
    names.add(name);
    await allowReturn.future;
    return true;
  }

  @override
  Future<List<Printer>> listPrinters() async => const <Printer>[];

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
  ) async => true;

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
  ) async* {}
}

Widget _transferHarness(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: WarehouseTransferPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-INV-026 transfer history print sends the selected PDF',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-transfer-print-product',
        code: 'M02-W1-TRANSFER-PRINT',
        name: 'M02 W1 transfer print product',
        stock: 0,
      ));
      final source = await store.inventory.createWarehouse(
        name: 'M02 W1 print source',
        code: 'M02-W1-PS',
      );
      final destination = await store.inventory.createWarehouse(
        name: 'M02 W1 print destination',
        code: 'M02-W1-PD',
      );
      await store.inventory.adjustStock(
        productId: 'm02-w1-transfer-print-product',
        warehouseId: source.id,
        quantityDelta: 8,
        reason: 'M02 W1 transfer print fixture',
      );
      final order = await store.inventory.createWarehouseTransferOrder(
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(
            productId: 'm02-w1-transfer-print-product',
            productName: 'M02 W1 transfer print product',
            quantity: 3,
          ),
        ],
      );
      final database = SqliteMigrationManager.database!;
      final persistedBefore = await database.customSelect(
        '''
        SELECT id, order_no, total_units, items_json, updated_at
        FROM warehouse_transfer_orders WHERE id = ?
        ''',
        variables: [Variable<String>(order.id)],
      ).getSingle();
      final movementCountBefore = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements',
      ).getSingle();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-transfer-printer',
          fullName: 'Transfer printer',
          username: 'm02-w1-transfer-printer',
          passwordHash: '',
          roleId: 'm02-w1-transfer-printer',
        ),
        currentRole: 'm02-w1-transfer-printer',
        permissions: const <String>{AppPermission.inventoryWarehousesManage},
        rememberLogin: false,
      );
      final previousPlatform = PrintingPlatform.instance;
      final capturedPlatform = _CapturedTransferPrintingPlatform();
      PrintingPlatform.instance = capturedPlatform;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(_transferHarness(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(WarehouseTransferPage)),
      );
      await tester.tap(find.text(tr.text('recent_transfer_orders')));
      await tester.pumpAndSettle();
      expect(find.text(order.orderNo), findsOneWidget);
      await tester.tap(find.byTooltip('Print'));
      await tester.pumpAndSettle();

      expect(capturedPlatform.capturedName, order.orderNo);
      expect(capturedPlatform.capturedLayout, isNotNull);
      final pdfBytes = await capturedPlatform.capturedLayout!(PdfPageFormat.a4);
      expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
      expect(pdfBytes.length, greaterThan(500));
      final persistedAfter = await database.customSelect(
        '''
        SELECT id, order_no, total_units, items_json, updated_at
        FROM warehouse_transfer_orders WHERE id = ?
        ''',
        variables: [Variable<String>(order.id)],
      ).getSingle();
      final movementCountAfter = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements',
      ).getSingle();
      expect(persistedAfter.read<String>('id'), order.id);
      expect(persistedAfter.read<String>('order_no'), order.orderNo);
      expect(
        persistedAfter.read<double>('total_units'),
        persistedBefore.read<double>('total_units'),
      );
      expect(
        persistedAfter.read<String>('items_json'),
        persistedBefore.read<String>('items_json'),
      );
      expect(
        persistedAfter.read<String>('updated_at'),
        persistedBefore.read<String>('updated_at'),
      );
      expect(movementCountAfter.data['n'], movementCountBefore.data['n']);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W1-INV-026 concurrent transfer prints preserve one order',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-transfer-concurrent-print-product',
        code: 'M02-W1-CONCURRENT-PRINT',
        name: 'M02 W1 concurrent print product',
        stock: 0,
      ));
      final source = await store.inventory.createWarehouse(
        name: 'M02 W1 concurrent print source',
        code: 'M02-W1-CPS',
      );
      final destination = await store.inventory.createWarehouse(
        name: 'M02 W1 concurrent print destination',
        code: 'M02-W1-CPD',
      );
      await store.inventory.adjustStock(
        productId: 'm02-w1-transfer-concurrent-print-product',
        warehouseId: source.id,
        quantityDelta: 8,
        reason: 'M02 W1 concurrent transfer print fixture',
      );
      final order = await store.inventory.createWarehouseTransferOrder(
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(
            productId: 'm02-w1-transfer-concurrent-print-product',
            productName: 'M02 W1 concurrent print product',
            quantity: 3,
          ),
        ],
      );
      final database = SqliteMigrationManager.database!;
      final persistedBefore = await database.customSelect(
        '''
        SELECT id, order_no, total_units, items_json, updated_at
        FROM warehouse_transfer_orders WHERE id = ?
        ''',
        variables: [Variable<String>(order.id)],
      ).getSingle();
      final movementCountBefore = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements',
      ).getSingle();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-concurrent-transfer-printer',
          fullName: 'Concurrent transfer printer',
          username: 'm02-w1-concurrent-transfer-printer',
          passwordHash: '',
          roleId: 'm02-w1-concurrent-transfer-printer',
        ),
        currentRole: 'm02-w1-concurrent-transfer-printer',
        permissions: const <String>{AppPermission.inventoryWarehousesManage},
        rememberLogin: false,
      );
      final previousPlatform = PrintingPlatform.instance;
      final capturedPlatform = _ConcurrentTransferPrintingPlatform();
      PrintingPlatform.instance = capturedPlatform;
      addTearDown(() {
        if (!capturedPlatform.allowReturn.isCompleted) {
          capturedPlatform.allowReturn.complete();
        }
        PrintingPlatform.instance = previousPlatform;
      });

      await tester.pumpWidget(_transferHarness(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(WarehouseTransferPage)),
      );
      await tester.tap(find.text(tr.text('recent_transfer_orders')));
      await tester.pumpAndSettle();
      expect(find.text(order.orderNo), findsOneWidget);
      await tester.tap(find.byTooltip('Print'));
      await tester.tap(find.byTooltip('Print'));
      expect(capturedPlatform.callbacks, hasLength(2));
      expect(capturedPlatform.names, <String>[order.orderNo, order.orderNo]);

      capturedPlatform.allowReturn.complete();
      await tester.pumpAndSettle();
      final pdfs = await Future.wait<Uint8List>(
        capturedPlatform.callbacks.map((callback) => callback(PdfPageFormat.a4)),
      );
      expect(
        pdfs.every((bytes) =>
            String.fromCharCodes(bytes.take(4)) == '%PDF' && bytes.length > 500),
        isTrue,
      );
      final persistedAfter = await database.customSelect(
        '''
        SELECT id, order_no, total_units, items_json, updated_at
        FROM warehouse_transfer_orders WHERE id = ?
        ''',
        variables: [Variable<String>(order.id)],
      ).getSingle();
      final movementCountAfter = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements',
      ).getSingle();
      expect(persistedAfter.read<String>('id'), order.id);
      expect(persistedAfter.read<String>('order_no'), order.orderNo);
      expect(
        persistedAfter.read<double>('total_units'),
        persistedBefore.read<double>('total_units'),
      );
      expect(
        persistedAfter.read<String>('items_json'),
        persistedBefore.read<String>('items_json'),
      );
      expect(
        persistedAfter.read<String>('updated_at'),
        persistedBefore.read<String>('updated_at'),
      );
      expect(movementCountAfter.data['n'], movementCountBefore.data['n']);
    },
  );
}
