import 'dart:async';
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
    final durableBatchBeforeExport = Map<String, Object?>.from(
      (await db.customSelect(
        'SELECT id, product_id, supplier_batch_number, initial_quantity, '
        'version, sync_status FROM inventory_batches WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>('w12-export-lot')],
      ).getSingle()).data,
    );
    final durableBalanceBeforeExport = Map<String, Object?>.from(
      (await db.customSelect(
        'SELECT id, batch_id, product_id, warehouse_id, quantity, '
        'reserved_quantity, version, sync_status '
        'FROM inventory_batch_balances WHERE batch_id = ?',
        variables: <Variable<Object>>[Variable<String>('w12-export-lot')],
      ).getSingle()).data,
    );
    Future<List<int>> syncSideEffectCounts() async => <int>[
          (await db.customSelect(
            'SELECT COUNT(*) AS n FROM sync_events',
          ).getSingle()).read<int>('n'),
          (await db.customSelect(
            'SELECT COUNT(*) AS n FROM pending_sync_changes',
          ).getSingle()).read<int>('n'),
          (await db.customSelect(
            'SELECT COUNT(*) AS n FROM sync_queue',
          ).getSingle()).read<int>('n'),
        ];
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
      File('${directory.path}/expiry-ui.csv'),
      File('${directory.path}/expiry-retry.csv'),
      File('${directory.path}/expiry-overlap-a.csv'),
      File('${directory.path}/expiry-overlap-b.csv'),
    ];
    var nextOutput = 0;
    var overlappingPickerCalls = 0;
    final bothOverlappingPickersEntered = Completer<void>();
    final releaseOverlappingPickers = Completer<void>();
    const picker = MethodChannel('miguelruivo.flutter.plugins.filepicker');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(picker, (call) async {
      if (call.method != 'saveFile') {
        throw PlatformException(code: 'unexpected-method', message: call.method);
      }
      final outputIndex = nextOutput++;
      if (outputIndex >= 2) {
        overlappingPickerCalls += 1;
        if (overlappingPickerCalls == 2 &&
            !bothOverlappingPickersEntered.isCompleted) {
          bothOverlappingPickersEntered.complete();
        }
        await releaseOverlappingPickers.future;
      }
      return outputs[outputIndex].path;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(picker, null);
      if (!releaseOverlappingPickers.isCompleted) {
        releaseOverlappingPickers.complete();
      }
    });

    await tester.tap(find.byTooltip('Export CSV'));
    await tester.pumpAndSettle();
    expect(await outputs[0].exists(), isTrue);
    final firstCsv = await outputs[0].readAsString();
    expect(firstCsv, contains('LOT-EXPORT-W12'));
    expect(firstCsv, contains('4.0'));
    final csvLines = firstCsv.trim().split('\n');
    expect(csvLines, hasLength(2));
    List<String> cells(String line) => line
        .split(',')
        .map((cell) => cell.startsWith('"') && cell.endsWith('"')
            ? cell.substring(1, cell.length - 1).replaceAll('""', '"')
            : cell)
        .toList(growable: false);
    final csvValues = Map<String, String>.fromIterables(
      cells(csvLines.first),
      cells(csvLines.last),
    );
    expect(csvValues['productId'], product.id);
    expect(csvValues['productName'], product.name);
    expect(csvValues['warehouseId'], warehouse.id);
    expect(csvValues['supplierBatchNumber'], 'LOT-EXPORT-W12');
    expect(csvValues['quantity'], '4.0');
    await SqlResultExportService.exportRows(
      rows: reportRows,
      format: 'csv',
      baseFileName: 'w12-expiry-report-retry',
    );
    expect(await outputs[1].readAsString(), firstCsv);
    // AUD-T01C-W12-INV027-CONCURRENCY: hold both actual page actions at the
    // file-picker boundary until each export has reached that boundary.
    final syncCountsBeforeOverlap = await syncSideEffectCounts();
    await tester.tap(find.byTooltip('Export CSV'));
    await tester.pump();
    await tester.tap(find.byTooltip('Export CSV'));
    await tester.pump();
    await bothOverlappingPickersEntered.future.timeout(
      const Duration(seconds: 2),
    );
    expect(overlappingPickerCalls, 2);
    releaseOverlappingPickers.complete();
    await tester.pumpAndSettle();
    expect(await outputs[2].exists(), isTrue);
    expect(await outputs[3].exists(), isTrue);
    expect(await outputs[2].readAsString(), firstCsv);
    expect(await outputs[3].readAsString(), firstCsv);
    expect(
      Map<String, Object?>.from(
        (await db.customSelect(
          'SELECT id, product_id, supplier_batch_number, initial_quantity, '
          'version, sync_status FROM inventory_batches WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>('w12-export-lot')],
        ).getSingle()).data,
      ),
      durableBatchBeforeExport,
    );
    expect(
      Map<String, Object?>.from(
        (await db.customSelect(
          'SELECT id, batch_id, product_id, warehouse_id, quantity, '
          'reserved_quantity, version, sync_status '
          'FROM inventory_batch_balances WHERE batch_id = ?',
          variables: <Variable<Object>>[Variable<String>('w12-export-lot')],
        ).getSingle()).data,
      ),
      durableBalanceBeforeExport,
    );
    expect(await syncSideEffectCounts(), syncCountsBeforeOverlap);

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
