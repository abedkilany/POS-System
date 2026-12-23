import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/batch_inventory_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/sql_result_export_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/inventory_batch.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('AUD-T01C-W12-026 expiry export checks access and writes restart-safe CSV rows',
      (tester) async {
    // AUD-T01C-W12-INV027-CALCULATION
    // AUD-T01C-W12-INV027-CONCURRENCY
    // AUD-T01C-W12-INV027-CROSS_MODULE
    // AUD-T01C-W12-INV027-INVALID_BOUNDARY
    // AUD-T01C-W12-INV027-RESTART
    // AUD-T01C-W12-INV027-RETRY_IDEMPOTENCY
    final store = await support.readyPhase5SqliteStore();
    final product = support
        .phase5Product(id: 'w12-export-product', code: 'W12-EXP', stock: 0)
        .copyWith(expiryTrackingEnabled: true, expiryEntryRequired: true);
    await store.catalog.addOrUpdateProduct(product);
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 export warehouse',
      code: 'W12-EXW',
    );
    final db = SqliteMigrationManager.database!;
    await db.transaction(() => BatchInventoryService(db).receiveInTransaction(
      product: product,
      warehouseId: warehouse.id,
      purchaseId: 'w12-export-receipt',
      purchaseLineIndex: 0,
      expectedQuantity: 4,
      allocations: <BatchAllocation>[
        BatchAllocation(
          batchId: 'w12-export-lot',
          quantity: 4,
          expirationDate: DateTime.now().add(const Duration(days: 70)),
          supplierBatchNumber: 'LOT-EXPORT-W12',
        ),
      ],
      receivedAt: DateTime.now(),
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
      deviceId: 'w12-device',
    ));
    final reportRows = (await LocalDatabaseService.getInventoryBatchReportFromSqlite())!
        .map((row) => Map<String, Object?>.from(row))
        .toList(growable: false);
    expect(reportRows, hasLength(1));
    expect(reportRows.single['productName'], product.name);
    expect(reportRows.single['supplierBatchNumber'], 'LOT-EXPORT-W12');
    expect((reportRows.single['quantity'] as num).toDouble(), 4);
    expect(reportRows.single['warehouseId'], warehouse.id);
    await expectLater(
      SqlResultExportService.exportRows(
        rows: const <Map<String, Object?>>[],
        format: 'csv',
        baseFileName: 'w12-empty-expiry',
      ),
      throwsStateError,
    );

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-expiry-reader',
        fullName: 'W12 Expiry Reader',
        username: 'w12-expiry-reader',
        passwordHash: '',
        roleId: 'w12-expiry-reader',
        extraPermissions: <String>{AppPermission.inventoryView},
      ),
      currentRole: 'W12 Expiry Reader',
      permissions: <String>{AppPermission.inventoryView},
      rememberLogin: false,
    );
    await tester.pumpWidget(_inventoryApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unified Batch'));
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(find.byTooltip('Export CSV')).onPressed, isNull);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-expiry-exporter',
        fullName: 'W12 Expiry Exporter',
        username: 'w12-expiry-exporter',
        passwordHash: '',
        roleId: 'w12-expiry-exporter',
        extraPermissions: <String>{AppPermission.inventoryView, AppPermission.reportsExport},
      ),
      currentRole: 'W12 Expiry Exporter',
      permissions: <String>{AppPermission.inventoryView, AppPermission.reportsExport},
      rememberLogin: false,
    );
    await tester.pumpWidget(_inventoryApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unified Batch'));
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(find.byTooltip('Export CSV')).onPressed, isNotNull);

    final directory = await Directory.systemTemp.createTemp('w12-expiry-export-');
    final outputs = <File>[
      File('${directory.path}/expiry-a.csv'),
      File('${directory.path}/expiry-b.csv'),
      File('${directory.path}/expiry-retry.csv'),
    ];
    var nextOutput = 0;
    const picker = MethodChannel('miguelruivo.flutter.plugins.filepicker');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(picker, (call) async {
      if (call.method != 'saveFile') {
        throw PlatformException(code: 'unexpected-method', message: call.method);
      }
      return outputs[nextOutput++].path;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(picker, null);
    });

    await Future.wait<void>(<Future<void>>[
      SqlResultExportService.exportRows(
        rows: reportRows,
        format: 'csv',
        baseFileName: 'w12-expiry-report-a',
      ),
      SqlResultExportService.exportRows(
        rows: reportRows,
        format: 'csv',
        baseFileName: 'w12-expiry-report-b',
      ),
    ]);
    final firstCsv = await outputs[0].readAsString();
    final secondCsv = await outputs[1].readAsString();
    expect(firstCsv, contains('LOT-EXPORT-W12'));
    expect(firstCsv, contains('4.0'));
    expect(firstCsv, secondCsv);
    await SqlResultExportService.exportRows(
      rows: reportRows,
      format: 'csv',
      baseFileName: 'w12-expiry-report-retry',
    );
    expect(await outputs[2].readAsString(), firstCsv);

    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    final rowsAfterRestart = await LocalDatabaseService.getInventoryBatchReportFromSqlite();
    expect(rowsAfterRestart, hasLength(1));
    expect(rowsAfterRestart!.single['supplierBatchNumber'], 'LOT-EXPORT-W12');
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
    await directory.delete(recursive: true);
  });
}

Widget _inventoryApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: InventoryPage(store: store)),
    );
