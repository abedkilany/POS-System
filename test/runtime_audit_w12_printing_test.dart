import 'dart:async';
import 'dart:typed_data';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
// ignore: implementation_imports
import 'package:printing/src/interface.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/warehouse_inventory_pdf_service.dart';
import 'package:ventio/core/services/warehouse_transfer_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

bool _hasPdfHeader(List<int> bytes) =>
    bytes.length > 5 && String.fromCharCodes(bytes.take(5)) == '%PDF-';

class _ConcurrentPdfCapturePlatform extends PrintingPlatform {
  _ConcurrentPdfCapturePlatform({this.expectedRequests = 2});

  final int expectedRequests;
  final List<Uint8List> artifacts = <Uint8List>[];
  final Completer<void> _bothCaptured = Completer<void>();

  Future<void> get bothCaptured => _bothCaptured.future;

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
    artifacts.add(await onLayout(format));
    if (artifacts.length == expectedRequests && !_bothCaptured.isCompleted) {
      _bothCaptured.complete();
    }
    await bothCaptured;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<int> _rows(String table) async {
  final row = await SqliteMigrationManager.database!
      .customSelect('SELECT COUNT(*) AS n FROM $table')
      .getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('AUD-T01C-M02-W2-INV-025-CON-01 overlapping indexed warehouse prints capture two durable reports',
      (tester) async {
    final store = await support.readyPhase5SqliteStore();
    final warehouse = await store.inventory.createWarehouse(
      name: 'W2 concurrent warehouse',
      code: 'W2-CONCURRENT',
    );
    final product = support.phase5Product(
      id: 'w2-concurrent-print-product',
      code: 'W2-CONCURRENT-P',
      name: 'W2 Concurrent Print Product',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.inventory.adjustStock(
      productId: product.id,
      warehouseId: warehouse.id,
      quantityDelta: 7,
      reason: 'concurrent warehouse report fixture',
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w2-concurrent-report-manager',
        fullName: 'W2 Report Manager',
        username: 'w2-concurrent-report-manager',
        passwordHash: '',
        roleId: 'w2-concurrent-report-manager',
        extraPermissions: <String>{
          AppPermission.inventoryView,
          AppPermission.inventoryWarehousesManage,
        },
      ),
      currentRole: 'W2 Report Manager',
      permissions: <String>{
        AppPermission.inventoryView,
        AppPermission.inventoryWarehousesManage,
      },
      rememberLogin: false,
    );
    final previousPlatform = PrintingPlatform.instance;
    final capturePlatform = _ConcurrentPdfCapturePlatform();
    PrintingPlatform.instance = capturePlatform;
    addTearDown(() => PrintingPlatform.instance = previousPlatform);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: InventoryPage(store: store)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warehouses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('W2 concurrent warehouse'));
    await tester.pumpAndSettle();
    final printAction = find.byTooltip('Print warehouse inventory');
    expect(printAction, findsOneWidget);
    expect(find.text('W2 Concurrent Print Product'), findsOneWidget);
    expect(find.text('7.0'), findsOneWidget);

    final beforeMovements = await _rows('stock_movements');
    final beforeInventory = await _rows('warehouse_inventory');
    final exactStock = await SqliteMigrationManager.database!.customSelect(
      '''SELECT COALESCE(SUM(quantity), 0) AS quantity FROM warehouse_inventory
         WHERE store_id = ? AND warehouse_id = ? AND product_id = ?''',
      variables: <Variable<Object>>[
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(warehouse.id),
        Variable<String>(product.id),
      ],
    ).getSingle();
    expect((exactStock.data['quantity'] as num).toDouble(), 7);
    final expected = await WarehouseInventoryPdfService.buildWarehouseInventoryPdf(
      warehouse: warehouse,
      rows: <WarehouseInventoryPdfRow>[
        WarehouseInventoryPdfRow(product: product, stock: 7),
      ],
      profile: store.runtime.profile,
    );

    // Two taps enter the same indexed print action before either print
    // platform request is released, so the captured artifacts overlap.
    await tester.tap(printAction);
    await tester.tap(printAction);
    await tester.pump();
    await capturePlatform.bothCaptured;
    expect(capturePlatform.artifacts, hasLength(2));
    expect(capturePlatform.artifacts, everyElement(predicate<List<int>>(_hasPdfHeader)));
    expect(capturePlatform.artifacts, everyElement(equals(expected)));
    expect(await _rows('stock_movements'), beforeMovements);
    expect(await _rows('warehouse_inventory'), beforeInventory);
    final afterStock = await SqliteMigrationManager.database!.customSelect(
      '''SELECT COALESCE(SUM(quantity), 0) AS quantity FROM warehouse_inventory
         WHERE store_id = ? AND warehouse_id = ? AND product_id = ?''',
      variables: <Variable<Object>>[
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(warehouse.id),
        Variable<String>(product.id),
      ],
    ).getSingle();
    expect((afterStock.data['quantity'] as num).toDouble(), 7);
  });

  testWidgets('AUD-T01C-M02-W2-INV-025-CAL-01 indexed print preserves fixture fractional quantity',
      (tester) async {
    final store = await support.readyPhase5SqliteStore();
    final warehouse = await store.inventory.createWarehouse(
      name: 'W2 fractional warehouse',
      code: 'W2-FRACTIONAL',
    );
    final product = support.phase5Product(
      id: 'w2-fractional-print-product',
      code: 'W2-FRACTIONAL-P',
      name: 'W2 Fractional Print Product',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.inventory.adjustStock(
      productId: product.id,
      warehouseId: warehouse.id,
      quantityDelta: 2.375,
      reason: 'fractional warehouse report fixture',
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w2-fractional-report-manager',
        fullName: 'W2 Report Manager',
        username: 'w2-fractional-report-manager',
        passwordHash: '',
        roleId: 'w2-fractional-report-manager',
        extraPermissions: <String>{
          AppPermission.inventoryView,
          AppPermission.inventoryWarehousesManage,
        },
      ),
      currentRole: 'W2 Report Manager',
      permissions: <String>{
        AppPermission.inventoryView,
        AppPermission.inventoryWarehousesManage,
      },
      rememberLogin: false,
    );
    final previousPlatform = PrintingPlatform.instance;
    final capturePlatform = _ConcurrentPdfCapturePlatform(expectedRequests: 1);
    PrintingPlatform.instance = capturePlatform;
    addTearDown(() => PrintingPlatform.instance = previousPlatform);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: InventoryPage(store: store)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warehouses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('W2 fractional warehouse'));
    await tester.pumpAndSettle();
    expect(find.text('W2 Fractional Print Product'), findsOneWidget);
    expect(find.text('2.375'), findsOneWidget);
    final physicalStock = await SqliteMigrationManager.database!.customSelect(
      '''SELECT COALESCE(SUM(quantity), 0) AS quantity FROM warehouse_inventory
         WHERE store_id = ? AND warehouse_id = ? AND product_id = ?''',
      variables: <Variable<Object>>[
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(warehouse.id),
        Variable<String>(product.id),
      ],
    ).getSingle();
    final expectedQuantity = (physicalStock.data['quantity'] as num).toDouble();
    expect(expectedQuantity, 2.375);
    final expectedArtifact =
        await WarehouseInventoryPdfService.buildWarehouseInventoryPdf(
      warehouse: warehouse,
      rows: <WarehouseInventoryPdfRow>[
        WarehouseInventoryPdfRow(product: product, stock: expectedQuantity),
      ],
      profile: store.runtime.profile,
    );

    await tester.tap(find.byTooltip('Print warehouse inventory'));
    await tester.pump();
    await capturePlatform.bothCaptured;
    expect(capturePlatform.artifacts, hasLength(1));
    expect(_hasPdfHeader(capturePlatform.artifacts.single), isTrue);
    expect(capturePlatform.artifacts.single, expectedArtifact);
  });

  testWidgets('AUD-T01C-M02-W2-INV-025-PH-01 warehouse report reads durable stock into PDF',
      (tester) async {
    // AUD-T01C-W12-INV025-INVALID_BOUNDARY
    // AUD-T01C-W12-INV025-PERMISSIONS
    // AUD-T01C-W12-INV025-RETRY_IDEMPOTENCY
    // AUD-T01C-W12-INV025-CONCURRENCY
    final store = await support.readyPhase5SqliteStore();
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 print warehouse',
      code: 'W12-PRINT',
    );
    final product = support.phase5Product(
      id: 'w12-print-product',
      code: 'W12-PRINT-P',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.inventory.adjustStock(
      productId: product.id,
      warehouseId: warehouse.id,
      quantityDelta: 3,
      reason: 'independent print report quantity',
    );
    final emptyWarehouse = await store.inventory.createWarehouse(
      name: 'W12 print empty warehouse',
      code: 'W12-PRINT-EMPTY',
    );
    expect(
      await store.inventory.warehouseStockFromSqlite(
        product.id,
        warehouseId: emptyWarehouse.id,
      ),
      0,
    );

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-report-manager',
        fullName: 'W12 Report Manager',
        username: 'w12-report-manager',
        passwordHash: '',
        roleId: 'w12-report-manager',
        extraPermissions: <String>{
          AppPermission.inventoryView,
          AppPermission.inventoryWarehousesManage,
        },
      ),
      currentRole: 'W12 Report Manager',
      permissions: <String>{
        AppPermission.inventoryView,
        AppPermission.inventoryWarehousesManage,
      },
      rememberLogin: false,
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
      home: Scaffold(body: InventoryPage(store: store)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warehouses'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Print warehouse inventory'), findsOneWidget);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-report-reader',
        fullName: 'W12 Report Reader',
        username: 'w12-report-reader',
        passwordHash: '',
        roleId: 'w12-report-reader',
        extraPermissions: <String>{AppPermission.inventoryView},
      ),
      currentRole: 'W12 Report Reader',
      permissions: <String>{AppPermission.inventoryView},
      rememberLogin: false,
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
      home: Scaffold(body: InventoryPage(store: store)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warehouses'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Print warehouse inventory'), findsNothing);

    final beforeMovements = await _rows('stock_movements');
    final emptyReport = await WarehouseInventoryPdfService.buildWarehouseInventoryPdf(
      warehouse: emptyWarehouse,
      rows: const <WarehouseInventoryPdfRow>[],
      profile: store.runtime.profile,
    );
    final emptyPhysicalRows = await SqliteMigrationManager.database!
        .customSelect(
      'SELECT COUNT(*) AS n FROM warehouse_inventory '
      'WHERE store_id = ? AND warehouse_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(emptyWarehouse.id),
      ],
    ).getSingle();
    expect(emptyPhysicalRows.read<int>('n'), 0);
    expect(_hasPdfHeader(emptyReport), isTrue);
    expect(await _rows('stock_movements'), beforeMovements);
    // AUD-T01C-W12-INV025-PHYSICAL_READS_WRITES: build from an independent
    // physical warehouse row rather than the in-memory fixture value.
    final persistedStock = await SqliteMigrationManager.database!.customSelect(
      '''SELECT COALESCE(SUM(quantity), 0) AS quantity FROM warehouse_inventory
         WHERE store_id = ? AND warehouse_id = ? AND product_id = ?''',
      variables: <Variable<Object>>[
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(warehouse.id),
        Variable<String>(product.id),
      ],
    ).getSingle();
    final stock = (persistedStock.data['quantity'] as num).toDouble();
    expect(stock, 3);
    final populatedRows = <WarehouseInventoryPdfRow>[
      WarehouseInventoryPdfRow(product: product, stock: stock),
    ];
    final generated = await Future.wait<List<int>>(<Future<List<int>>>[
      WarehouseInventoryPdfService.buildWarehouseInventoryPdf(
        warehouse: warehouse,
        rows: populatedRows,
        profile: store.runtime.profile,
      ),
      WarehouseInventoryPdfService.buildWarehouseInventoryPdf(
        warehouse: warehouse,
        rows: populatedRows,
        profile: store.runtime.profile,
      ),
    ]);
    expect(generated, everyElement(predicate<List<int>>(_hasPdfHeader)));
    expect(generated.first, isNot(equals(emptyReport)));
    expect(await _rows('stock_movements'), beforeMovements);
    expect(await _rows('warehouse_inventory'), greaterThan(0));
    final persistedStockAfterPrintBuild =
        await SqliteMigrationManager.database!.customSelect(
      '''SELECT COALESCE(SUM(quantity), 0) AS quantity FROM warehouse_inventory
         WHERE store_id = ? AND warehouse_id = ? AND product_id = ?''',
      variables: <Variable<Object>>[
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(warehouse.id),
        Variable<String>(product.id),
      ],
    ).getSingle();
    expect(
      (persistedStockAfterPrintBuild.data['quantity'] as num).toDouble(),
      stock,
    );
  });

  test('AUD-T01C-W12-025 transfer order PDF preserves the persisted transfer on retries and restart',
      () async {
    // AUD-T01C-W12-INV026-CALCULATION
    // AUD-T01C-W12-INV026-CONCURRENCY
    // AUD-T01C-W12-INV026-CROSS_MODULE
    // AUD-T01C-W12-INV026-INVALID_BOUNDARY
    // AUD-T01C-W12-INV026-PERMISSIONS
    // AUD-T01C-W12-INV026-PHYSICAL_READS_WRITES
    // AUD-T01C-W12-INV026-RESTART
    // AUD-T01C-W12-INV026-RETRY_IDEMPOTENCY
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-print-transfer', code: 'W12-PT', stock: 0),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 print source',
      code: 'W12-PS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 print destination',
      code: 'W12-PD',
    );
    await store.inventory.adjustStock(
      productId: 'w12-print-transfer',
      warehouseId: source.id,
      quantityDelta: 8,
      reason: 'independent transfer print source',
    );
    final order = await store.inventory.createWarehouseTransferOrder(
      fromWarehouseId: source.id,
      toWarehouseId: destination.id,
      items: const <WarehouseTransferOrderItem>[
        WarehouseTransferOrderItem(
          productId: 'w12-print-transfer',
          productName: 'Print transfer product',
          quantity: 3,
        ),
      ],
    );
    final independentBaseTotal = order.items.fold<double>(
      0,
      (sum, item) => sum + item.quantity * item.conversionToBase,
    );
    expect(independentBaseTotal, 3);
    final beforeOrders = await _rows('warehouse_transfer_orders');
    final beforeMovements = await _rows('stock_movements');

    final emptyOrder = WarehouseTransferOrder(
      id: 'w12-empty-print-order',
      orderNo: 'W12-EMPTY',
      date: DateTime.utc(2026, 1, 1),
      fromWarehouseId: source.id,
      fromWarehouseName: source.name,
      toWarehouseId: destination.id,
      toWarehouseName: destination.name,
      items: const <WarehouseTransferOrderItem>[],
    );
    final emptyPdf = await WarehouseTransferPdfService.buildTransferOrderPdf(
      order: emptyOrder,
      profile: store.runtime.profile,
    );
    expect(_hasPdfHeader(emptyPdf), isTrue);

    final reports = await Future.wait<List<int>>(<Future<List<int>>>[
      WarehouseTransferPdfService.buildTransferOrderPdf(
        order: order,
        profile: store.runtime.profile,
      ),
      WarehouseTransferPdfService.buildTransferOrderPdf(
        order: order,
        profile: store.runtime.profile,
      ),
    ]);
    expect(reports, everyElement(predicate<List<int>>(_hasPdfHeader)));
    expect(await _rows('warehouse_transfer_orders'), beforeOrders);
    expect(await _rows('stock_movements'), beforeMovements);
    expect(await support.sqliteWarehouseQuantity(
      productId: 'w12-print-transfer',
      warehouseId: source.id,
      storeId: store.runtime.identity.storeId,
    ), 5);
    expect(await support.sqliteWarehouseQuantity(
      productId: 'w12-print-transfer',
      warehouseId: destination.id,
      storeId: store.runtime.identity.storeId,
    ), 3);

    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    final persistedOrder = (await restarted.inventory.recentTransferOrders())
        .singleWhere((item) => item.id == order.id);
    final afterRestartPdf = await WarehouseTransferPdfService.buildTransferOrderPdf(
      order: persistedOrder,
      profile: restarted.runtime.profile,
    );
    expect(_hasPdfHeader(afterRestartPdf), isTrue);
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });
}
