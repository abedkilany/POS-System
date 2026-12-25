import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/batch_inventory_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/inventory_batch.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _inventoryHarness(AppStore store) => MaterialApp(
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

Future<void> _denyMovementRead(AppStore store) async {
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'w12-no-movement-read',
      fullName: 'W12 No Movement Read',
      username: 'w12-no-movement-read',
      passwordHash: '',
      roleId: 'w12-no-movement-read',
    ),
    currentRole: 'W12 No Movement Read',
    permissions: <String>{},
    rememberLogin: false,
  );
}

Future<int> _matchingRows(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<double> _warehouseQuantity(
  AppStore store,
  String productId,
  String warehouseId,
) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''SELECT COALESCE(SUM(quantity), 0) AS quantity FROM warehouse_inventory
       WHERE store_id = ? AND warehouse_id = ? AND product_id = ?''',
    variables: <Variable<Object>>[
      Variable<String>(store.runtime.identity.storeId),
      Variable<String>(warehouseId),
      Variable<String>(productId),
    ],
  ).getSingle();
  return (row.data['quantity'] as num).toDouble();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-W12-012 traceBatch rejects bad bounds and follows a transfer batch',
      () async {
    // AUD-T01C-W12-INV023-INVALID_BOUNDARY
    // AUD-T01C-W12-INV023-PERMISSIONS
    // AUD-T01C-W12-INV023-CALCULATION
    // AUD-T01C-W12-INV023-CROSS_MODULE
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-trace-product', code: 'W12-TR', stock: 0, cost: 2),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 trace source',
      code: 'W12-TRS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 trace destination',
      code: 'W12-TRD',
    );
    await store.inventory.adjustStock(
      productId: 'w12-trace-product',
      warehouseId: source.id,
      quantityDelta: 6,
      reason: 'independently tracked trace source quantity',
    );
    final order = await store.inventory.createWarehouseTransferOrder(
      fromWarehouseId: source.id,
      toWarehouseId: destination.id,
      items: const <WarehouseTransferOrderItem>[
        WarehouseTransferOrderItem(
          productId: 'w12-trace-product',
          productName: 'Trace product',
          quantity: 2,
        ),
      ],
    );
    final transferBatch = await SqliteMigrationManager.database!.customSelect(
      "SELECT batch_id FROM stock_movements WHERE movement_group_id = ? AND movement_type = 'transfer_in' AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    final batchId = transferBatch.data['batch_id'] as String;
    final persistedDestinationBalance = await SqliteMigrationManager.database!.customSelect(
      'SELECT quantity FROM inventory_batch_balances WHERE batch_id = ? AND store_id = ? AND warehouse_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(batchId),
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(destination.id),
      ],
    ).getSingle();
    final persistedTransferMovement = await SqliteMigrationManager.database!.customSelect(
      "SELECT movement_type, quantity, reference_id, movement_group_id "
      "FROM stock_movements WHERE batch_id = ? AND store_id = ? "
      "AND movement_type = 'transfer_in' AND deleted_at = ''",
      variables: <Variable<Object>>[
        Variable<String>(batchId),
        Variable<String>(store.runtime.identity.storeId),
      ],
    ).getSingle();
    expect(persistedTransferMovement.data['reference_id'], order.id);
    expect(persistedTransferMovement.data['movement_group_id'], order.id);
    expect((persistedTransferMovement.data['quantity'] as num).toDouble(), 2);
    await expectLater(store.inventory.traceBatch(''), throwsArgumentError);
    await expectLater(
      store.inventory.traceBatch(batchId, maxDepth: 33),
      throwsArgumentError,
    );
    await _denyMovementRead(store);
    await expectLater(
      store.inventory.traceBatch(batchId),
      throwsStateError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-trace-reader',
        fullName: 'W12 Trace Reader',
        username: 'w12-trace-reader',
        passwordHash: '',
        roleId: 'w12-trace-reader',
        extraPermissions: <String>{AppPermission.inventoryMovementsView},
      ),
      currentRole: 'W12 Trace Reader',
      permissions: <String>{AppPermission.inventoryMovementsView},
      rememberLogin: false,
    );
    final trace = await store.inventory.traceBatch(batchId, maxDepth: 0);
    expect(trace['rootBatchId'], batchId);
    expect(trace['batchCount'], 1);
    expect(trace['movementCount'], greaterThanOrEqualTo(2));
    final rootBalances = ((trace['batches'] as List<dynamic>).single
        as Map<String, dynamic>)['balances'] as List<dynamic>;
    expect(
      (persistedDestinationBalance.data['quantity'] as num).toDouble(),
      2,
    );
    expect(
      rootBalances.any((balance) =>
          (balance as Map<String, dynamic>)['warehouseId'] == destination.id &&
          (balance['quantity'] as num).toDouble() ==
              (persistedDestinationBalance.data['quantity'] as num).toDouble()),
      isTrue,
    );
    expect(
      (trace['references'] as Map<String, dynamic>)['warehouseTransfer'],
      contains(order.id),
    );
  });

  test('AUD-T01C-W12-013 integrity audit flags broken transfer batch conservation',
      () async {
    // AUD-T01C-W12-INV024-INVALID_BOUNDARY
    // AUD-T01C-W12-INV024-PERMISSIONS
    // AUD-T01C-W12-INV024-CALCULATION
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-audit-product', code: 'W12-IA', stock: 0, cost: 3),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 audit source',
      code: 'W12-AS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 audit destination',
      code: 'W12-AD',
    );
    await store.inventory.adjustStock(
      productId: 'w12-audit-product',
      warehouseId: source.id,
      quantityDelta: 6,
      reason: 'audit fixture source quantity',
    );
    final order = await store.inventory.createWarehouseTransferOrder(
      fromWarehouseId: source.id,
      toWarehouseId: destination.id,
      items: const <WarehouseTransferOrderItem>[
        WarehouseTransferOrderItem(
          productId: 'w12-audit-product',
          productName: 'Audit product',
          quantity: 2,
        ),
      ],
    );
    final persistedTransferRows = await SqliteMigrationManager.database!
        .customSelect(
      '''
      SELECT movement_type AS movementType, warehouse_id AS warehouseId,
             batch_id AS batchId, quantity
      FROM stock_movements
      WHERE movement_group_id = ? AND deleted_at = ''
        AND movement_type IN ('transfer_out', 'transfer_in')
      ORDER BY movement_type
      ''',
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).get();
    expect(persistedTransferRows, hasLength(2));
    final persistedOut = persistedTransferRows.singleWhere(
      (row) => row.read<String>('movementType') == 'transfer_out',
    );
    final persistedIn = persistedTransferRows.singleWhere(
      (row) => row.read<String>('movementType') == 'transfer_in',
    );
    expect(persistedOut.read<String>('warehouseId'), source.id);
    expect(persistedOut.read<double>('quantity'), -2);
    expect(persistedIn.read<String>('warehouseId'), destination.id);
    expect(persistedIn.read<double>('quantity'), 2);
    final healthy = await store.inventory.verifyTraceabilityIntegrity();
    expect(healthy['healthy'], isTrue);
    expect(healthy['issueCount'], 0);
    expect(healthy['movementCount'], greaterThanOrEqualTo(3));
    expect(healthy['warehouseCount'], greaterThanOrEqualTo(2));

    await _denyMovementRead(store);
    await expectLater(
      store.inventory.verifyTraceabilityIntegrity(),
      throwsStateError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-integrity-reader',
        fullName: 'W12 Integrity Reader',
        username: 'w12-integrity-reader',
        passwordHash: '',
        roleId: 'w12-integrity-reader',
        extraPermissions: <String>{AppPermission.inventoryMovementsView},
      ),
      currentRole: 'W12 Integrity Reader',
      permissions: <String>{AppPermission.inventoryMovementsView},
      rememberLogin: false,
    );
    await SqliteMigrationManager.database!.customStatement(
      "UPDATE stock_movements SET quantity = quantity - 1 WHERE movement_group_id = ? AND movement_type = 'transfer_in' AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(order.id)],
    );
    final report = await store.inventory.verifyTraceabilityIntegrity();
    final issues = report['issues'] as List<dynamic>;
    expect(report['healthy'], isFalse);
    expect(report['issueCount'], greaterThan(0));
    expect(
      issues.any((issue) =>
          (issue as Map<String, dynamic>)['code'] ==
          'warehouse_transfer_traceability_mismatch'),
      isTrue,
    );
  });

  testWidgets('AUD-T01C-W12-014 warehouse stock view denies unauthorized balance reads',
      (tester) async {
    // AUD-T01C-W12-INV021-INVALID_BOUNDARY
    // AUD-T01C-W12-INV021-PERMISSIONS
    final store = await support.readyPhase5SqliteStore();
    expect(
      await store.inventory.warehouseStockFromSqlite(
        'w12-absent-product',
        warehouseId: 'w12-absent-warehouse',
      ),
      0,
    );
    await _denyMovementRead(store);
    await tester.pumpWidget(_inventoryHarness(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warehouses').last);
    await tester.pumpAndSettle();
    expect(find.text('Create warehouse'), findsNothing);
  });

  testWidgets(
      'AUD-T01C-W12-015 transfer history displays the persisted order on the inventory route',
      (tester) async {
    // AUD-T01C-W12-INV022-NORMAL: the history route returns the created order.
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-history-product', code: 'W12-HI', stock: 0),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 history source',
      code: 'W12-HS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 history destination',
      code: 'W12-HD',
    );
    await store.inventory.adjustStock(
      productId: 'w12-history-product',
      warehouseId: source.id,
      quantityDelta: 4,
      reason: 'history fixture',
    );
    final order = await store.inventory.createWarehouseTransferOrder(
      fromWarehouseId: source.id,
      toWarehouseId: destination.id,
      items: const <WarehouseTransferOrderItem>[
        WarehouseTransferOrderItem(
          productId: 'w12-history-product',
          productName: 'History product',
          quantity: 1,
        ),
      ],
    );
    final history = await store.inventory.recentTransferOrders(limit: -4);
    expect(history.length, 1);
    expect(history.single.id, order.id);
    expect(history.single.items.single.baseQuantity, 1);
    final persistedOrder = await SqliteMigrationManager.database!.customSelect(
      "SELECT id, order_no, from_warehouse_id, to_warehouse_id, items_json "
      "FROM warehouse_transfer_orders WHERE id = ? AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    expect(persistedOrder.data['id'], order.id);
    expect(persistedOrder.data['order_no'], order.orderNo);
    expect(persistedOrder.data['from_warehouse_id'], source.id);
    expect(persistedOrder.data['to_warehouse_id'], destination.id);
    final persistedItems = jsonDecode(persistedOrder.data['items_json'] as String) as List;
    expect(persistedItems, hasLength(1));
    expect(persistedItems.single['productId'], 'w12-history-product');
    expect(persistedItems.single['baseQuantity'], 1);

    // AUD-T01C-W12-INV022-PERMISSIONS
    await _denyMovementRead(store);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: WarehouseTransferPage(store: store)),
    ));
    await tester.pumpAndSettle();
    expect(
      find.text('This section is not available for your current role.'),
      findsOneWidget,
    );
    expect(find.text(order.orderNo), findsNothing);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-history-manager',
        fullName: 'W12 History Manager',
        username: 'w12-history-manager',
        passwordHash: '',
        roleId: 'w12-history-manager',
        extraPermissions: <String>{AppPermission.inventoryWarehousesManage},
      ),
      currentRole: 'W12 History Manager',
      permissions: <String>{AppPermission.inventoryWarehousesManage},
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
      home: Scaffold(body: WarehouseTransferPage(store: store)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recent transfer orders'));
    await tester.pumpAndSettle();
    expect(find.text(order.orderNo), findsOneWidget);
    expect(
      find.textContaining('${source.name} → ${destination.name}'),
      findsOneWidget,
    );
  });

  testWidgets('AUD-T01C-W12-017 movement history denies access and filters persisted adjustments',
      (tester) async {
    // AUD-T01C-W12-INV028-INVALID_BOUNDARY
    // AUD-T01C-W12-INV028-PERMISSIONS
    // AUD-T01C-W12-INV028-CALCULATION
    final store = await support.readyPhase5SqliteStore();
    final product = support.phase5Product(
      id: 'w12-history-product',
      code: 'W12-HISTORY',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 history warehouse',
      code: 'W12-HW',
    );
    await store.inventory.adjustStock(
      productId: product.id,
      warehouseId: warehouse.id,
      quantityDelta: 2,
      reason: 'independent W12 movement fixture',
    );
    final persistedMovement = await SqliteMigrationManager.database!.customSelect(
      'SELECT id, product_id, warehouse_id, quantity, reason FROM stock_movements '
      'WHERE product_id = ? AND warehouse_id = ? AND reason = ? '
      "AND deleted_at = ''",
      variables: <Variable<Object>>[
        Variable<String>(product.id),
        Variable<String>(warehouse.id),
        Variable<String>('independent W12 movement fixture'),
      ],
    ).getSingle();
    final movementId = persistedMovement.read<String>('id');
    expect(movementId, isNotEmpty);
    expect(persistedMovement.read<String>('product_id'), product.id);
    expect(persistedMovement.read<String>('warehouse_id'), warehouse.id);
    expect(persistedMovement.read<double>('quantity'), 2);
    expect(
      persistedMovement.read<String>('reason'),
      'independent W12 movement fixture',
    );
    final visibleMovement = store.inventory.stockMovements
        .singleWhere((movement) => movement.id == movementId);
    expect(visibleMovement.productId, persistedMovement.read<String>('product_id'));
    expect(visibleMovement.warehouseId, persistedMovement.read<String>('warehouse_id'));
    expect(visibleMovement.quantity, persistedMovement.read<double>('quantity'));
    expect(visibleMovement.reason, persistedMovement.read<String>('reason'));
    await _denyMovementRead(store);
    await tester.pumpWidget(_inventoryHarness(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stock movements').first);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text(product.name), findsNothing);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-history-reader',
        fullName: 'W12 History Reader',
        username: 'w12-history-reader',
        passwordHash: '',
        roleId: 'w12-history-reader',
        extraPermissions: <String>{AppPermission.inventoryMovementsView},
      ),
      currentRole: 'W12 History Reader',
      permissions: <String>{AppPermission.inventoryMovementsView},
      rememberLogin: false,
    );
    await tester.pumpWidget(_inventoryHarness(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stock movements').first);
    await tester.pumpAndSettle();
    expect(find.text(product.name), findsOneWidget);
    expect(find.text('+2.0'), findsOneWidget);
    expect(find.textContaining('independent W12 movement fixture'), findsOneWidget);

    final search = find.byType(TextField).first;
    await tester.enterText(search, 'W12-no-such-reference');
    await tester.pumpAndSettle();
    expect(find.text(product.name), findsNothing);
  });


  testWidgets('AUD-T01C-W12-018 unified batch view enforces inventory access and shows persisted quantity',
      (tester) async {
    // AUD-T01C-W12-INV029-INVALID_BOUNDARY
    // AUD-T01C-W12-INV029-PERMISSIONS
    // AUD-T01C-W12-INV029-CALCULATION
    // AUD-T01C-W12-INV029-CROSS_MODULE
    final store = await support.readyPhase5SqliteStore();
    final product = support
        .phase5Product(id: 'w12-batch-view', code: 'W12-BV', stock: 0)
        .copyWith(expiryTrackingEnabled: true, expiryEntryRequired: true);
    await store.catalog.addOrUpdateProduct(product);
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 batch view warehouse',
      code: 'W12-BVW',
    );
    final db = SqliteMigrationManager.database!;
    final batches = BatchInventoryService(db);
    await expectLater(
      db.transaction(() => batches.receiveInTransaction(
        product: product,
        warehouseId: warehouse.id,
        purchaseId: 'w12-batch-purchase',
        purchaseLineIndex: 0,
        expectedQuantity: 4,
        allocations: <BatchAllocation>[
          BatchAllocation(
            batchId: 'w12-batch-lot',
            quantity: 3,
            expirationDate: DateTime.now().add(const Duration(days: 60)),
            supplierBatchNumber: 'LOT-W12',
          ),
        ],
        receivedAt: DateTime.now(),
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: 'w12-device',
      )),
      throwsA(anything),
    );
    expect(await _matchingRows(
      'inventory_batches',
      "id = ?",
      <Variable<Object>>[const Variable<String>('w12-batch-lot')],
    ), 0);

    await db.transaction(() => batches.receiveInTransaction(
      product: product,
      warehouseId: warehouse.id,
      purchaseId: 'w12-batch-purchase',
      purchaseLineIndex: 0,
      expectedQuantity: 4,
      allocations: <BatchAllocation>[
        BatchAllocation(
          batchId: 'w12-batch-lot',
          quantity: 4,
          expirationDate: DateTime.now().add(const Duration(days: 60)),
          supplierBatchNumber: 'LOT-W12',
        ),
      ],
      receivedAt: DateTime.now(),
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
      deviceId: 'w12-device',
    ));
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-batch-denied',
        fullName: 'W12 Batch Denied',
        username: 'w12-batch-denied',
        passwordHash: '',
        roleId: 'w12-batch-denied',
      ),
      currentRole: 'W12 Batch Denied',
      permissions: <String>{},
      rememberLogin: false,
    );
    await tester.pumpWidget(_inventoryHarness(store));
    await tester.pumpAndSettle();
    expect(find.text('LOT-W12'), findsNothing);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-batch-viewer',
        fullName: 'W12 Batch Viewer',
        username: 'w12-batch-viewer',
        passwordHash: '',
        roleId: 'w12-batch-viewer',
        extraPermissions: <String>{AppPermission.inventoryView},
      ),
      currentRole: 'W12 Batch Viewer',
      permissions: <String>{AppPermission.inventoryView},
      rememberLogin: false,
    );
    await tester.pumpWidget(_inventoryHarness(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unified Batch'));
    await tester.pumpAndSettle();
    expect(find.text(product.name), findsOneWidget);
    expect(find.textContaining('LOT-W12'), findsOneWidget);
    expect(find.textContaining('Quantity: 4'), findsOneWidget);
  });

  testWidgets('AUD-T01C-W12-016 transfer draft add/remove stays local and permission gated',
      (tester) async {
    // AUD-T01C-W12-INV030-PERMISSIONS
    // AUD-T01C-W12-INV022-PERMISSIONS
    // AUD-T01C-W12-INV030-INVALID_BOUNDARY
    // AUD-T01C-W12-INV030-CALCULATION
    // AUD-T01C-W12-INV030-PHYSICAL_READS_WRITES
    // AUD-T01C-W12-INV030-CROSS_MODULE
    // AUD-T01C-W12-INV030-REVERSAL
    // AUD-T01C-W12-INV031-PERMISSIONS
    // AUD-T01C-W12-INV031-CALCULATION
    // AUD-T01C-W12-INV031-PHYSICAL_READS_WRITES
    // AUD-T01C-W12-INV031-CROSS_MODULE
    // AUD-T01C-W12-INV031-REVERSAL
    // AUD-T01C-W12-INV032-PERMISSIONS
    // AUD-T01C-W12-INV032-CALCULATION
    // AUD-T01C-W12-INV032-REVERSAL
    // AUD-T01C-W12-INV030-RESTART
    // AUD-T01C-W12-INV031-RESTART
    // AUD-T01C-W12-INV032-RESTART
    final store = await support.readyPhase5SqliteStore();
    final product = support.phase5Product(
      id: 'w12-draft-product',
      code: 'W12-DRAFT',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    final source = await store.inventory.createWarehouse(
      name: 'W12 draft source',
      code: 'W12-DS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    await store.inventory.createWarehouse(
      name: 'W12 draft destination',
      code: 'W12-DD',
    );
    await store.inventory.adjustStock(
      productId: product.id,
      warehouseId: source.id,
      quantityDelta: 5,
      reason: 'independent draft availability fixture',
    );

    await _denyMovementRead(store);
    await tester.pumpWidget(_inventoryHarness(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warehouses'));
    await tester.pumpAndSettle();
    expect(find.text('Create warehouse'), findsNothing);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: WarehouseTransferPage(store: store)),
    ));
    await tester.pumpAndSettle();
    expect(
      find.text('This section is not available for your current role.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text(product.name), findsNothing);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-transfer-drafter',
        fullName: 'W12 Transfer Drafter',
        username: 'w12-transfer-drafter',
        passwordHash: '',
        roleId: 'w12-transfer-drafter',
        extraPermissions: <String>{AppPermission.inventoryWarehousesManage},
      ),
      currentRole: 'W12 Transfer Drafter',
      permissions: <String>{AppPermission.inventoryWarehousesManage},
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
      home: Scaffold(body: WarehouseTransferPage(store: store)),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Available: 5'), findsOneWidget);
    await tester.tap(find.text(product.name));
    await tester.pumpAndSettle();
    expect(find.text(product.name), findsWidgets);
    expect(find.textContaining('(1)'), findsOneWidget);
    expect(find.textContaining('Total: 5'), findsOneWidget);
    // AUD-T01C-W12-INV031-CROSS_MODULE
    // AUD-T01C-W12-INV031-PHYSICAL_READS_WRITES
    // Adding the rendered product creates one
    // visible draft line while leaving the durable transfer and source stock
    // untouched until the user submits the transfer.
    expect(await _matchingRows(
      'warehouse_transfer_orders',
      "deleted_at = ''",
      const <Variable<Object>>[],
    ), 0);
    final sourceStock = await SqliteMigrationManager.database!.customSelect(
      '''SELECT COALESCE(SUM(quantity), 0) AS quantity FROM warehouse_inventory
         WHERE store_id = ? AND warehouse_id = ? AND product_id = ?''',
      variables: <Variable<Object>>[
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(source.id),
        Variable<String>(product.id),
      ],
    ).getSingle();
    expect((sourceStock.data['quantity'] as num).toDouble(), 5);
    await tester.enterText(find.byType(TextField).at(1), '2');
    await tester.pumpAndSettle();
    expect(find.textContaining('Total: 2'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    await restarted.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-transfer-restarted',
        fullName: 'W12 Transfer Restarted',
        username: 'w12-transfer-restarted',
        passwordHash: '',
        roleId: 'w12-transfer-restarted',
        extraPermissions: <String>{AppPermission.inventoryWarehousesManage},
      ),
      currentRole: 'W12 Transfer Restarted',
      permissions: <String>{AppPermission.inventoryWarehousesManage},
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
      home: Scaffold(body: WarehouseTransferPage(store: restarted)),
    ));
    await tester.pumpAndSettle();
    // AUD-T01C-W12-INV031-RESTART: the unsubmitted cart is intentionally
    // page-local and must start empty after reopening the AppStore.
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.textContaining('(0)'), findsOneWidget);
    expect(find.textContaining('Total: 0'), findsOneWidget);
    expect(await _matchingRows(
      'warehouse_transfer_orders',
      "deleted_at = ''",
      const <Variable<Object>>[],
    ), 0);
    expect(await _warehouseQuantity(restarted, product.id, source.id), 5);

    await tester.tap(find.text(product.name).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '2');
    await tester.pumpAndSettle();
    expect(find.textContaining('Total: 2'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), '6');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton).first);
    await tester.pumpAndSettle();
    expect(await _matchingRows(
      'warehouse_transfer_orders',
      "deleted_at = ''",
      const <Variable<Object>>[],
    ), 0);
    expect(await _warehouseQuantity(restarted, product.id, source.id), 5);

    // AUD-T01C-W12-INV031-NORMAL
    // AUD-T01C-W12-INV031-REVERSAL: removing this line restores the local
    // draft to its empty state while preserving the catalog product.
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.textContaining('(0)'), findsOneWidget);
    expect(find.textContaining('Total: 0'), findsOneWidget);
    expect(find.text(product.name), findsOneWidget);
    expect(await _warehouseQuantity(restarted, product.id, source.id), 5);
    expect(await _matchingRows(
      'warehouse_transfer_orders',
      "deleted_at = ''",
      const <Variable<Object>>[],
    ), 0);
  });
}
