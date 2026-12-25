import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/inventory_count.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _countRows(String table, String where, List<Variable<Object>> vars) async {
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
) =>
    support.sqliteWarehouseQuantity(
      productId: productId,
      warehouseId: warehouseId,
      storeId: store.runtime.identity.storeId,
    );

Future<bool> _completes(Future<void> operation) async {
  try {
    await operation;
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _denyInventoryOperations(AppStore store) async {
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'w12-readonly',
      fullName: 'W12 Read Only',
      username: 'w12-readonly',
      passwordHash: '',
      roleId: 'w12-readonly',
    ),
    currentRole: 'W12 Read Only',
    permissions: <String>{},
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-W12-001 count session snapshots only persisted warehouse stock',
      () async {
    // AUD-T01C-W12-INV012-PERMISSIONS
    // AUD-T01C-W12-INV012-FAILURE_ATOMICITY
    // AUD-T01C-W12-INV012-RESTART
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-count-snapshot', code: 'W12-CS', stock: 0),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 count snapshot',
      code: 'W12-CS',
    );
    await store.inventory.adjustStock(
      productId: 'w12-count-snapshot',
      warehouseId: warehouse.id,
      quantityDelta: 7,
      reason: 'independent opening count',
    );

    await _denyInventoryOperations(store);
    await expectLater(
      store.inventory.createInventoryCountSession(warehouseId: warehouse.id),
      throwsStateError,
    );
    expect(
      await _countRows(
        'inventory_counts',
        "warehouse_id = ? AND deleted_at = ''",
        <Variable<Object>>[Variable<String>(warehouse.id)],
      ),
      0,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-manager',
        fullName: 'W12 Manager',
        username: 'w12-manager',
        passwordHash: '',
        roleId: 'w12-manager',
        extraPermissions: <String>{AppPermission.inventoryCountsManage},
      ),
      currentRole: 'W12 Manager',
      permissions: <String>{AppPermission.inventoryCountsManage},
      rememberLogin: false,
    );

    final session = await store.inventory.createInventoryCountSession(
      warehouseId: warehouse.id,
      notes: '  aisle 4 count  ',
    );
    final line = session.lines.singleWhere(
      (item) => item.productId == 'w12-count-snapshot',
    );
    expect(line.snapshotStock, 7);
    expect(session.notes, 'aisle 4 count');
    final persisted = await BusinessSqliteStore.readInventoryCounts(
      SqliteMigrationManager.database!,
    );
    expect(persisted.map((item) => item.id), contains(session.id));
    expect(
      persisted.singleWhere((item) => item.id == session.id)
          .lines.singleWhere((item) => item.productId == 'w12-count-snapshot')
          .snapshotStock,
      7,
    );
    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(
      restarted.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id)
          .lines
          .singleWhere((item) => item.productId == 'w12-count-snapshot')
          .snapshotStock,
      7,
    );
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  test('AUD-T01C-W12-002 count line rejects negative and unknown products atomically',
      () async {
    // AUD-T01C-W12-INV013-INVALID_BOUNDARY
    // AUD-T01C-W12-INV013-PERMISSIONS
    // AUD-T01C-W12-INV013-PHYSICAL_READS_WRITES
    // AUD-T01C-W12-INV013-CROSS_MODULE
    // AUD-T01C-W12-INV013-FAILURE_ATOMICITY
    // AUD-T01C-W12-INV013-RESTART
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-line-product', code: 'W12-LP', stock: 0),
    );
    final session = await store.inventory.createInventoryCountSession();
    await expectLater(
      store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: 'w12-line-product',
        countedQty: -0.01,
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: 'w12-missing-product',
        countedQty: 1,
      ),
      throwsArgumentError,
    );
    final before = (await BusinessSqliteStore.readInventoryCounts(
      SqliteMigrationManager.database!,
    )).singleWhere((item) => item.id == session.id);
    expect(before.lines.singleWhere((line) => line.productId == 'w12-line-product').isCounted, isFalse);

    await _denyInventoryOperations(store);
    await expectLater(
      store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: 'w12-line-product',
        countedQty: 3,
      ),
      throwsStateError,
    );
    final afterDeniedWrite = (await BusinessSqliteStore.readInventoryCounts(
      SqliteMigrationManager.database!,
    )).singleWhere((item) => item.id == session.id);
    expect(afterDeniedWrite.lines.singleWhere((line) => line.productId == 'w12-line-product').isCounted, isFalse);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-counter-valid',
        fullName: 'W12 Counter',
        username: 'w12-counter-valid',
        passwordHash: '',
        roleId: 'w12-counter-valid',
        extraPermissions: <String>{AppPermission.inventoryCountsManage},
      ),
      currentRole: 'W12 Counter',
      permissions: <String>{AppPermission.inventoryCountsManage},
      rememberLogin: false,
    );
    await store.inventory.countInventoryLine(
      sessionId: session.id,
      productId: 'w12-line-product',
      countedQty: 3,
    );
    expect(
      await store.inventory.warehouseStockFromSqlite('w12-line-product'),
      0,
    );
    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    final reloaded = restarted.inventory.inventoryCountSessions
        .singleWhere((item) => item.id == session.id);
    expect(
      reloaded.lines.singleWhere((line) => line.productId == 'w12-line-product').countedQty,
      3,
    );
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  test('AUD-T01C-W12-003 resetting a count line is repeatable and retained in SQLite',
      () async {
    // AUD-T01C-W12-INV014-PHYSICAL_READS_WRITES
    // AUD-T01C-W12-INV014-RETRY_IDEMPOTENCY
    // AUD-T01C-W12-INV014-CONCURRENCY
    // AUD-T01C-W12-INV014-FAILURE_ATOMICITY
    // AUD-T01C-W12-INV014-INVALID_BOUNDARY
    // AUD-T01C-W12-INV014-PERMISSIONS
    // AUD-T01C-W12-INV014-CROSS_MODULE
    // AUD-T01C-W12-INV014-RESTART
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-reset-product', code: 'W12-RP', stock: 0),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 reset warehouse',
      code: 'W12-RW',
    );
    await store.inventory.adjustStock(
      productId: 'w12-reset-product',
      warehouseId: warehouse.id,
      quantityDelta: 8,
      reason: 'opening stock before line reset',
    );
    final session = await store.inventory.createInventoryCountSession();
    await store.inventory.countInventoryLine(
      sessionId: session.id,
      productId: 'w12-reset-product',
      countedQty: 5,
      note: 'first pass',
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-reset-denied',
        fullName: 'W12 Reset Denied',
        username: 'w12-reset-denied',
        passwordHash: '',
        roleId: 'w12-reset-denied',
      ),
      currentRole: 'W12 Reset Denied',
      permissions: <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.resetInventoryCountLine(
        sessionId: session.id,
        productId: 'w12-reset-product',
      ),
      throwsStateError,
    );
    expect(
      (await BusinessSqliteStore.readInventoryCounts(
        SqliteMigrationManager.database!,
      )).singleWhere((item) => item.id == session.id)
          .lines.singleWhere((item) => item.productId == 'w12-reset-product')
          .countedQty,
      5,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-reset-manager',
        fullName: 'W12 Reset Manager',
        username: 'w12-reset-manager',
        passwordHash: '',
        roleId: 'w12-reset-manager',
        extraPermissions: <String>{AppPermission.inventoryCountsManage},
      ),
      currentRole: 'W12 Reset Manager',
      permissions: <String>{AppPermission.inventoryCountsManage},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.resetInventoryCountLine(
        sessionId: session.id,
        productId: 'w12-missing-reset-line',
      ),
      throwsArgumentError,
    );
    final resetOperations = await Future.wait<bool>(<Future<bool>>[
      _completes(store.inventory.resetInventoryCountLine(
        sessionId: session.id,
        productId: 'w12-reset-product',
      )),
      _completes(store.inventory.resetInventoryCountLine(
        sessionId: session.id,
        productId: 'w12-reset-product',
      )),
    ]);
    expect(resetOperations, everyElement(isTrue));
    final persisted = (await BusinessSqliteStore.readInventoryCounts(
      SqliteMigrationManager.database!,
    )).singleWhere((item) => item.id == session.id);
    final line = persisted.lines.singleWhere(
      (item) => item.productId == 'w12-reset-product',
    );
    expect(line.isCounted, isFalse);
    expect(line.countedQty, isNull);
    expect(persisted.status, 'open');
    expect(await _warehouseQuantity(store, 'w12-reset-product', warehouse.id), 8);
    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(
      restarted.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id)
          .lines
          .singleWhere((item) => item.productId == 'w12-reset-product')
          .isCounted,
      isFalse,
    );
    expect(
      await restarted.inventory.warehouseStockFromSqlite(
        'w12-reset-product',
        warehouseId: warehouse.id,
      ),
      8,
    );
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  test('AUD-T01C-W12-004 approval posts counted stock and accounting once',
      () async {
    // AUD-T01C-W12-INV015-RESTART
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w12-approve-product',
        code: 'W12-AP',
        stock: 0,
        cost: 4,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 approve',
      code: 'W12-AP',
    );
    await store.inventory.adjustStock(
      productId: 'w12-approve-product',
      warehouseId: warehouse.id,
      quantityDelta: 8,
      reason: 'independently counted opening stock',
    );
    final session = await store.inventory.createInventoryCountSession(
      warehouseId: warehouse.id,
    );
    await store.inventory.countInventoryLine(
      sessionId: session.id,
      productId: 'w12-approve-product',
      countedQty: 5,
    );
    final approvals = await Future.wait<bool>(<Future<bool>>[
      _completes(store.inventory.approveInventoryCount(session.id)),
      _completes(store.inventory.approveInventoryCount(session.id)),
    ]);
    expect(approvals.where((value) => value).length, 1);
    expect(approvals.where((value) => !value).length, 1);
    expect(await _warehouseQuantity(store, 'w12-approve-product', warehouse.id), 5);
    expect(
      await _countRows(
        'stock_movements',
        "reference_id = ? AND movement_type = 'count_adjustment' AND deleted_at = ''",
        <Variable<Object>>[Variable<String>(session.id)],
      ),
      1,
    );
    expect(
      await _countRows(
        'journal_entries',
        "reference_type = 'inventory_count' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
        <Variable<Object>>[Variable<String>(session.id)],
      ),
      1,
    );
    expect(
      await _countRows(
        'sync_events',
        "entity_type = 'inventory_count' AND entity_id = ?",
        <Variable<Object>>[Variable<String>(session.id)],
      ),
      greaterThan(0),
    );
    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(
      restarted.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id)
          .status,
      'approved',
    );
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  test('AUD-T01C-W12-005 a later movement blocks count approval without partial posting',
      () async {
    // This stale-count failure scenario is retained for review context only;
    // the assignment for INV-015 does not include failure_atomicity.
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-stale-count', code: 'W12-SC', stock: 0),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 stale count',
      code: 'W12-SC',
    );
    await store.inventory.adjustStock(
      productId: 'w12-stale-count',
      warehouseId: warehouse.id,
      quantityDelta: 8,
      reason: 'opening count before recount',
    );
    final session = await store.inventory.createInventoryCountSession(
      warehouseId: warehouse.id,
    );
    await store.inventory.countInventoryLine(
      sessionId: session.id,
      productId: 'w12-stale-count',
      countedQty: 6,
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    await store.inventory.adjustStock(
      productId: 'w12-stale-count',
      warehouseId: warehouse.id,
      quantityDelta: 1,
      reason: 'sale arrived after the count was recorded',
    );
    await expectLater(
      store.inventory.approveInventoryCount(session.id),
      throwsStateError,
    );
    expect(await _warehouseQuantity(store, 'w12-stale-count', warehouse.id), 9);
    expect(await _countRows('stock_movements', "reference_id = ? AND movement_type = 'count_adjustment' AND deleted_at = ''", <Variable<Object>>[Variable<String>(session.id)]), 0);
    expect(await _countRows('journal_entries', "reference_type = 'inventory_count' AND reference_id = ? AND deleted_at = ''", <Variable<Object>>[Variable<String>(session.id)]), 0);
    final persisted = (await BusinessSqliteStore.readInventoryCounts(
      SqliteMigrationManager.database!,
    )).singleWhere((item) => item.id == session.id);
    expect(persisted.status, 'open');
  });

  test('AUD-T01C-W12-006 transfer order moves each batch once and remains traceable',
      () async {
    // AUD-T01C-W12-INV018-CROSS_MODULE
    // AUD-T01C-W12-INV018-SYNC
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-transfer-product', code: 'W12-TP', stock: 0, cost: 3),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 transfer source',
      code: 'W12-TS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 transfer destination',
      code: 'W12-TD',
    );
    await store.inventory.adjustStock(
      productId: 'w12-transfer-product',
      warehouseId: source.id,
      quantityDelta: 9,
      reason: 'independent source count',
    );
    final order = await store.inventory.createWarehouseTransferOrder(
      fromWarehouseId: source.id,
      toWarehouseId: destination.id,
      items: const <WarehouseTransferOrderItem>[
        WarehouseTransferOrderItem(
          productId: 'w12-transfer-product',
          productName: 'W12 transfer product',
          quantity: 4,
        ),
      ],
      notes: '  aisle transfer  ',
    );
    expect(order.totalUnits, 4);
    expect(order.notes, 'aisle transfer');
    final syncEvent = store.sync.pendingChanges.singleWhere(
      (change) =>
          change.entityType == 'warehouse_transfer_order' &&
          change.entityId == order.id &&
          change.operation == 'create',
    );
    expect(syncEvent.payload['fromWarehouseId'], source.id);
    expect(syncEvent.payload['toWarehouseId'], destination.id);
    final syncedLines = syncEvent.payload['items'] as List<dynamic>;
    expect(syncedLines, hasLength(1));
    expect(syncedLines.single['productId'], 'w12-transfer-product');
    expect(syncedLines.single['baseQuantity'], 4);
    expect(await _warehouseQuantity(store, 'w12-transfer-product', source.id), 5);
    expect(await _warehouseQuantity(store, 'w12-transfer-product', destination.id), 4);
    expect(
      await store.inventory.recentTransferOrders(),
      contains(predicate<WarehouseTransferOrder>((row) => row.id == order.id)),
    );
    expect(
      await _countRows(
        'stock_movements',
        "movement_group_id = ? AND deleted_at = ''",
        <Variable<Object>>[Variable<String>(order.id)],
      ),
      greaterThanOrEqualTo(2),
    );
    final batchRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT batch_id FROM stock_movements WHERE movement_group_id = ? AND movement_type = 'transfer_in' AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    final trace = await store.inventory.traceBatch(batchRow.data['batch_id'] as String);
    expect(trace['rootBatchId'], batchRow.data['batch_id']);
    expect((trace['references'] as Map<String, dynamic>)['warehouseTransfer'], contains(order.id));
    // AUD-T01C-W12-INV022-RESTART
    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(
      await restarted.inventory.recentTransferOrders(),
      contains(predicate<WarehouseTransferOrder>((row) => row.id == order.id)),
    );
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  test('AUD-T01C-W12-007 transfer rejects invalid documents and rolls all lines back',
      () async {
    // Atomic rollback is observed for a create order, but this case is not
    // mapped to INV-018 because failure_atomicity is not assigned there.
    final store = await support.readyPhase5SqliteStore();
    for (final id in <String>['w12-rollback-a', 'w12-rollback-b']) {
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(id: id, code: id.toUpperCase(), stock: 0),
      );
    }
    final source = await store.inventory.createWarehouse(
      name: 'W12 rollback source',
      code: 'W12-RS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 rollback destination',
      code: 'W12-RD',
    );
    await store.inventory.adjustStock(
      productId: 'w12-rollback-a',
      warehouseId: source.id,
      quantityDelta: 10,
      reason: 'sufficient first line',
    );
    await store.inventory.adjustStock(
      productId: 'w12-rollback-b',
      warehouseId: source.id,
      quantityDelta: 2,
      reason: 'insufficient second line',
    );
    await expectLater(
      store.inventory.createWarehouseTransferOrder(
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(productId: 'w12-rollback-a', productName: 'A', quantity: 3),
          WarehouseTransferOrderItem(productId: 'w12-rollback-b', productName: 'B', quantity: 5),
        ],
      ),
      throwsStateError,
    );
    expect(await _warehouseQuantity(store, 'w12-rollback-a', source.id), 10);
    expect(await _warehouseQuantity(store, 'w12-rollback-b', source.id), 2);
    expect(await _warehouseQuantity(store, 'w12-rollback-a', destination.id), 0);
    expect(await _warehouseQuantity(store, 'w12-rollback-b', destination.id), 0);
    expect(await _countRows('warehouse_transfer_orders', "from_warehouse_id = ? AND deleted_at = ''", <Variable<Object>>[Variable<String>(source.id)]), 0);
  });

  test('AUD-T01C-W12-008 transfer order validates permissions and unique lines',
      () async {
    // AUD-T01C-W12-INV018-PERMISSIONS
    // AUD-T01C-W12-019-PERMISSIONS
    // AUD-T01C-W12-019-FAILURE_ATOMICITY
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-policy-product', code: 'W12-PP', stock: 0),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 policy source',
      code: 'W12-PS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 policy destination',
      code: 'W12-PD',
    );
    await store.inventory.adjustStock(
      productId: 'w12-policy-product',
      warehouseId: source.id,
      quantityDelta: 6,
      reason: 'policy fixture',
    );
    await _denyInventoryOperations(store);
    await expectLater(
      store.inventory.createWarehouseTransferOrder(
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(productId: 'w12-policy-product', productName: 'Policy', quantity: 2),
        ],
      ),
      throwsStateError,
    );
    await expectLater(
      store.inventory.transferStock(
        productId: 'w12-policy-product',
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        quantity: 2,
      ),
      throwsStateError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-warehouse-manager',
        fullName: 'W12 Warehouse Manager',
        username: 'w12-warehouse-manager',
        passwordHash: '',
        roleId: 'w12-warehouse-manager',
        extraPermissions: <String>{AppPermission.inventoryWarehousesManage},
      ),
      currentRole: 'W12 Warehouse Manager',
      permissions: <String>{AppPermission.inventoryWarehousesManage},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.createWarehouseTransferOrder(
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(productId: 'w12-policy-product', productName: 'Policy', quantity: 0),
        ],
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.inventory.createWarehouseTransferOrder(
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(productId: 'w12-policy-product', productName: 'Policy', quantity: 1),
          WarehouseTransferOrderItem(productId: 'w12-policy-product', productName: 'Policy duplicate', quantity: 1),
        ],
      ),
      throwsArgumentError,
    );
    expect(await _warehouseQuantity(store, 'w12-policy-product', source.id), 6);
    expect(await _warehouseQuantity(store, 'w12-policy-product', destination.id), 0);
  });

  test('AUD-T01C-W12-009 reversing an approved count restores the previous quantity once',
      () async {
    // AUD-T01C-W12-INV016-INVALID_BOUNDARY
    // AUD-T01C-W12-INV016-PERMISSIONS
    // AUD-T01C-W12-INV016-CALCULATION
    // AUD-T01C-W12-INV016-RETRY_IDEMPOTENCY
    // AUD-T01C-W12-INV016-CONCURRENCY
    // AUD-T01C-W12-INV016-FAILURE_ATOMICITY
    // AUD-T01C-W12-INV016-SYNC
    // AUD-T01C-W12-INV016-RESTART
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-reverse-product', code: 'W12-RV', stock: 0, cost: 2),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 reverse count',
      code: 'W12-RV',
    );
    await store.inventory.adjustStock(
      productId: 'w12-reverse-product',
      warehouseId: warehouse.id,
      quantityDelta: 8,
      reason: 'opening warehouse inventory',
    );
    final empty = await store.inventory.createInventoryCountSession(
      warehouseId: warehouse.id,
    );
    await expectLater(
      store.inventory.reverseInventoryCount(empty.id),
      throwsStateError,
    );
    await store.inventory.countInventoryLine(
      sessionId: empty.id,
      productId: 'w12-reverse-product',
      countedQty: 5,
    );
    await store.inventory.approveInventoryCount(empty.id);
    expect(await _warehouseQuantity(store, 'w12-reverse-product', warehouse.id), 5);

    await _denyInventoryOperations(store);
    await expectLater(
      store.inventory.reverseInventoryCount(empty.id, reason: 'unauthorized'),
      throwsStateError,
    );
    expect(await _warehouseQuantity(store, 'w12-reverse-product', warehouse.id), 5);
    expect(
      await _countRows(
        'stock_movements',
        "reference_id = ? AND reversal_of_movement_id <> '' AND deleted_at = ''",
        <Variable<Object>>[Variable<String>(empty.id)],
      ),
      0,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-counter',
        fullName: 'W12 Counter',
        username: 'w12-counter',
        passwordHash: '',
        roleId: 'w12-counter',
        extraPermissions: <String>{AppPermission.inventoryCountsManage},
      ),
      currentRole: 'W12 Counter',
      permissions: <String>{AppPermission.inventoryCountsManage},
      rememberLogin: false,
    );

    // AUD-T01C-W12-INV016-FAILURE_ATOMICITY: abort the final audit insert,
    // after reversal writes have entered the enclosing SQLite transaction.
    final db = SqliteMigrationManager.database!;
    final syncCountBeforeFailure = await _countRows(
      'sync_events',
      "entity_type = 'inventory_count' AND entity_id = ?",
      <Variable<Object>>[Variable<String>(empty.id)],
    );
    await db.customStatement('''
      CREATE TRIGGER w12_reject_count_reversal_audit
      BEFORE INSERT ON accounting_audit_log
      WHEN NEW.action = 'reverse_inventory_count'
        AND NEW.entity_id = '${empty.id}'
      BEGIN
        SELECT RAISE(ABORT, 'injected W12 count reversal audit failure');
      END
    ''');
    try {
      await expectLater(
        store.inventory.reverseInventoryCount(
          empty.id,
          reason: 'failure atomicity injection',
        ),
        throwsA(anything),
      );
      expect(
        store.inventory.inventoryCountSessions
            .singleWhere((session) => session.id == empty.id)
            .status,
        'approved',
      );
      final persistedCount = (await BusinessSqliteStore.readInventoryCounts(db))
          .singleWhere((session) => session.id == empty.id);
      expect(persistedCount.status, 'approved');
      expect(persistedCount.reversalJournalEntryId, isEmpty);
      expect(await _warehouseQuantity(store, 'w12-reverse-product', warehouse.id), 5);
      expect(
        await _countRows(
          'stock_movements',
          "reference_id = ? AND reversal_of_movement_id <> '' AND deleted_at = ''",
          <Variable<Object>>[Variable<String>(empty.id)],
        ),
        0,
      );
      expect(
        await _countRows(
          'sync_events',
          "entity_type = 'inventory_count' AND entity_id = ?",
          <Variable<Object>>[Variable<String>(empty.id)],
        ),
        syncCountBeforeFailure,
      );
      expect(
        await _countRows(
          'accounting_audit_log',
          "action = 'reverse_inventory_count' AND entity_id = ?",
          <Variable<Object>>[Variable<String>(empty.id)],
        ),
        0,
      );
    } finally {
      await db.customStatement(
        'DROP TRIGGER IF EXISTS w12_reject_count_reversal_audit',
      );
    }

    final concurrentReversals = await Future.wait<bool>(<Future<bool>>[
      _completes(store.inventory.reverseInventoryCount(
        empty.id,
        reason: 'supervisor confirmed original shelf quantity',
      )),
      _completes(store.inventory.reverseInventoryCount(
        empty.id,
        reason: 'second supervisor retry in parallel',
      )),
    ]);
    expect(concurrentReversals, everyElement(isTrue));
    await store.inventory.reverseInventoryCount(
      empty.id,
      reason: 'sequential idempotent replay',
    );
    expect(await _warehouseQuantity(store, 'w12-reverse-product', warehouse.id), 8);
    expect(
      await _countRows(
        'stock_movements',
        "reference_id = ? AND reversal_of_movement_id <> '' AND deleted_at = ''",
        <Variable<Object>>[Variable<String>(empty.id)],
      ),
      1,
    );
    expect(
      await _countRows(
        'sync_events',
        "entity_type = 'inventory_count' AND entity_id = ?",
        <Variable<Object>>[Variable<String>(empty.id)],
      ),
      greaterThan(1),
    );
    final reversalMovement = await SqliteMigrationManager.database!.customSelect(
      "SELECT id, quantity, reversal_of_movement_id FROM stock_movements "
      "WHERE reference_id = ? AND reversal_of_movement_id <> '' "
      "AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(empty.id)],
    ).getSingle();
    final movementEvent = await SqliteMigrationManager.database!.customSelect(
      "SELECT operation, payload_json FROM sync_events "
      "WHERE entity_type = 'stock_movement' AND entity_id = ?",
      variables: <Variable<Object>>[
        Variable<String>(reversalMovement.data['id'] as String),
      ],
    ).getSingle();
    expect(movementEvent.data['operation'], 'inventory_count_reversal');
    final movementPayload =
        jsonDecode(movementEvent.data['payload_json'] as String)
            as Map<String, dynamic>;
    expect(movementPayload['id'], reversalMovement.data['id']);
    expect(
      movementPayload['reversalOfMovementId'],
      reversalMovement.data['reversal_of_movement_id'],
    );
    expect(
      (movementPayload['quantity'] as num).toDouble(),
      (reversalMovement.data['quantity'] as num).toDouble(),
    );
    expect(movementPayload['syncStatus'], 'pending');
    final reversedCountEvents = await SqliteMigrationManager.database!.customSelect(
      "SELECT payload_json FROM sync_events "
      "WHERE entity_type = 'inventory_count' AND entity_id = ?",
      variables: <Variable<Object>>[Variable<String>(empty.id)],
    ).get();
    final reversedCountPayload = reversedCountEvents
        .map((row) => jsonDecode(row.data['payload_json'] as String)
            as Map<String, dynamic>)
        .singleWhere((payload) => payload['status'] == 'reversed');
    expect(reversedCountPayload['id'], empty.id);
    expect(reversedCountPayload['status'], 'reversed');
    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(
      restarted.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == empty.id)
          .status,
      'reversed',
    );
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  test('AUD-T01C-W12-010 editing a transfer replaces its effects at the expected version',
      () async {
    // AUD-T01C-W12-INV020-NORMAL
    // AUD-T01C-W12-INV020-INVALID_BOUNDARY
    // AUD-T01C-W12-INV020-PERMISSIONS
    // AUD-T01C-W12-INV020-CALCULATION
    // AUD-T01C-W12-INV020-PHYSICAL_READS_WRITES
    // AUD-T01C-W12-INV020-CROSS_MODULE
    // AUD-T01C-W12-INV020-RETRY_IDEMPOTENCY
    // AUD-T01C-W12-INV020-FAILURE_ATOMICITY
    // AUD-T01C-W12-INV020-REVERSAL
    // AUD-T01C-W12-INV020-SYNC
    // AUD-T01C-W12-INV018-REVERSAL
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-edit-product', code: 'W12-EP', stock: 0, cost: 4),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 edit source',
      code: 'W12-ES',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 edit destination',
      code: 'W12-ED',
    );
    await store.inventory.adjustStock(
      productId: 'w12-edit-product',
      warehouseId: source.id,
      quantityDelta: 12,
      reason: 'fixed source quantity for transfer edit',
    );
    final order = await store.inventory.createWarehouseTransferOrder(
      fromWarehouseId: source.id,
      toWarehouseId: destination.id,
      items: const <WarehouseTransferOrderItem>[
        WarehouseTransferOrderItem(
          productId: 'w12-edit-product',
          productName: 'Edit product',
          quantity: 3,
        ),
      ],
    );
    final edited = await store.inventory.editWarehouseTransferOrder(
      orderId: order.id,
      expectedVersion: order.version,
      fromWarehouseId: source.id,
      toWarehouseId: destination.id,
      items: const <WarehouseTransferOrderItem>[
        WarehouseTransferOrderItem(
          productId: 'w12-edit-product',
          productName: 'Edit product',
          quantity: 5,
        ),
      ],
      notes: 'corrected dispatch quantity',
    );
    expect(edited.version, order.version + 1);
    expect(edited.totalUnits, 5);
    expect(await _warehouseQuantity(store, 'w12-edit-product', source.id), 7);
    expect(await _warehouseQuantity(store, 'w12-edit-product', destination.id), 5);
    final db = SqliteMigrationManager.database!;
    final movementRowsBeforeFailure = await _countRows(
      'stock_movements',
      'reference_id = ? AND deleted_at = ?',
      <Variable<Object>>[Variable<String>(order.id), const Variable<String>('')],
    );
    await db.customStatement('''
      CREATE TEMP TRIGGER w12_reject_transfer_order_edit
      BEFORE UPDATE ON warehouse_transfer_orders
      BEGIN SELECT RAISE(ABORT, 'W12 injected transfer order write failure'); END
      ''');
    try {
      await expectLater(
        store.inventory.editWarehouseTransferOrder(
          orderId: order.id,
          expectedVersion: edited.version,
          fromWarehouseId: source.id,
          toWarehouseId: destination.id,
          items: const <WarehouseTransferOrderItem>[
            WarehouseTransferOrderItem(
              productId: 'w12-edit-product',
              productName: 'Edit product',
              quantity: 6,
            ),
          ],
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W12 injected transfer order write failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w12_reject_transfer_order_edit');
    }
    final persistedAfterFailure = (await BusinessSqliteStore.readWarehouseTransferOrders(db))
        .singleWhere((item) => item.id == order.id);
    expect(persistedAfterFailure.version, edited.version);
    expect(persistedAfterFailure.items.single.baseQuantity, 5);
    expect(await _warehouseQuantity(store, 'w12-edit-product', source.id), 7);
    expect(await _warehouseQuantity(store, 'w12-edit-product', destination.id), 5);
    expect(
      await _countRows(
        'stock_movements',
        'reference_id = ? AND deleted_at = ?',
        <Variable<Object>>[Variable<String>(order.id), const Variable<String>('')],
      ),
      movementRowsBeforeFailure,
    );
    expect(
      await _countRows(
        'sync_events',
        "entity_type = 'warehouse_transfer_order' AND entity_id = ? AND operation = 'posted_edit'",
        <Variable<Object>>[Variable<String>(order.id)],
      ),
      1,
    );
    await expectLater(
      store.inventory.editWarehouseTransferOrder(
        orderId: order.id,
        expectedVersion: order.version,
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(
            productId: 'w12-edit-product',
            productName: 'Edit product',
            quantity: 6,
          ),
        ],
      ),
      throwsStateError,
    );
    await expectLater(
      store.inventory.editWarehouseTransferOrder(
        orderId: order.id,
        expectedVersion: edited.version,
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(
            productId: 'w12-edit-product',
            productName: 'Edit product',
            quantity: 0,
          ),
        ],
      ),
      throwsArgumentError,
    );
    await _denyInventoryOperations(store);
    await expectLater(
      store.inventory.editWarehouseTransferOrder(
        orderId: order.id,
        expectedVersion: edited.version,
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(
            productId: 'w12-edit-product',
            productName: 'Edit product',
            quantity: 4,
          ),
        ],
      ),
      throwsStateError,
    );
    expect(await _warehouseQuantity(store, 'w12-edit-product', source.id), 7);
    expect(await _warehouseQuantity(store, 'w12-edit-product', destination.id), 5);
    expect(
      await _countRows(
        'stock_movements',
        "movement_group_id LIKE ? AND movement_type LIKE '%reversal' AND deleted_at = ''",
        <Variable<Object>>[Variable<String>('${order.id}:transfer_edit:%')],
      ),
      greaterThan(0),
    );
    expect(
      await _countRows(
        'warehouse_transfer_orders',
        'id = ? AND version = ? AND deleted_at = ?',
        <Variable<Object>>[
          Variable<String>(order.id),
          Variable<int>(edited.version),
          const Variable<String>(''),
        ],
      ),
      1,
    );
    expect(
      await _countRows(
        'sync_events',
        "entity_type = 'warehouse_transfer_order' AND entity_id = ? AND operation = 'posted_edit'",
        <Variable<Object>>[Variable<String>(order.id)],
      ),
      1,
    );
  });

  test('AUD-T01C-W12-011 transfer edit optimistic race accepts one version only',
      () async {
    // AUD-T01C-W12-INV020-CONCURRENCY
    // AUD-T01C-W12-INV020-RESTART
    // AUD-T01C-W12-INV018-RESTART
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-race-product', code: 'W12-RP2', stock: 0),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 race source',
      code: 'W12-RS2',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 race destination',
      code: 'W12-RD2',
    );
    await store.inventory.adjustStock(
      productId: 'w12-race-product',
      warehouseId: source.id,
      quantityDelta: 10,
      reason: 'race fixture',
    );
    final order = await store.inventory.createWarehouseTransferOrder(
      fromWarehouseId: source.id,
      toWarehouseId: destination.id,
      items: const <WarehouseTransferOrderItem>[
        WarehouseTransferOrderItem(productId: 'w12-race-product', productName: 'Race', quantity: 2),
      ],
    );
    final attempts = await Future.wait<bool>(<Future<bool>>[
      _completes(store.inventory.editWarehouseTransferOrder(
        orderId: order.id,
        expectedVersion: order.version,
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(productId: 'w12-race-product', productName: 'Race', quantity: 4),
        ],
      )),
      _completes(store.inventory.editWarehouseTransferOrder(
        orderId: order.id,
        expectedVersion: order.version,
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(productId: 'w12-race-product', productName: 'Race', quantity: 6),
        ],
      )),
    ]);
    expect(attempts.where((result) => result).length, 1);
    expect(attempts.where((result) => !result).length, 1);
    final persisted = (await store.inventory.recentTransferOrders())
        .singleWhere((item) => item.id == order.id);
    expect(persisted.version, order.version + 1);
    expect(persisted.items.single.baseQuantity, anyOf(4, 6));
    expect(
      (await _warehouseQuantity(store, 'w12-race-product', source.id)) +
          (await _warehouseQuantity(store, 'w12-race-product', destination.id)),
      10,
    );
    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    final afterRestart = (await restarted.inventory.recentTransferOrders())
        .singleWhere((item) => item.id == order.id);
    expect(afterRestart.version, order.version + 1);
    expect(afterRestart.items.single.baseQuantity, anyOf(4, 6));
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  test('AUD-T01C-W12-016 cancelled counts stay cancelled across replay and restart',
      () async {
    // AUD-T01C-W12-INV017-PERMISSIONS
    // AUD-T01C-W12-INV017-FAILURE_ATOMICITY
    // AUD-T01C-W12-INV017-RETRY_IDEMPOTENCY
    // AUD-T01C-W12-INV017-RESTART
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-cancel-product', code: 'W12-CC', stock: 0),
    );
    final session = await store.inventory.createInventoryCountSession();
    await store.inventory.countInventoryLine(
      sessionId: session.id,
      productId: 'w12-cancel-product',
      countedQty: 4,
    );
    await _denyInventoryOperations(store);
    await expectLater(
      store.inventory.cancelInventoryCount(session.id),
      throwsStateError,
    );
    expect(
      (await BusinessSqliteStore.readInventoryCounts(
        SqliteMigrationManager.database!,
      )).singleWhere((item) => item.id == session.id).status,
      'open',
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-cancel-manager',
        fullName: 'W12 Cancel Manager',
        username: 'w12-cancel-manager',
        passwordHash: '',
        roleId: 'w12-cancel-manager',
        extraPermissions: <String>{AppPermission.inventoryCountsManage},
      ),
      currentRole: 'W12 Cancel Manager',
      permissions: <String>{AppPermission.inventoryCountsManage},
      rememberLogin: false,
    );
    await store.inventory.cancelInventoryCount(session.id);
    final firstCancellation =
        (await BusinessSqliteStore.readInventoryCounts(
      SqliteMigrationManager.database!,
    )).singleWhere((item) => item.id == session.id);
    await store.inventory.cancelInventoryCount(session.id);
    final cancelled = (await BusinessSqliteStore.readInventoryCounts(
      SqliteMigrationManager.database!,
    )).singleWhere((item) => item.id == session.id);
    expect(cancelled.status, 'cancelled');
    expect(cancelled.updatedAt, firstCancellation.updatedAt);
    expect(cancelled.lines.singleWhere((line) => line.productId == 'w12-cancel-product').countedQty, 4);
    expect(await _countRows(
      'stock_movements',
      "reference_id = ? AND movement_type = 'count_adjustment' AND deleted_at = ''",
      <Variable<Object>>[Variable<String>(session.id)],
    ), 0);
    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(
      restarted.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id)
          .status,
      'cancelled',
    );
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  // AUD-T01C-W12-INV017-CONCURRENCY
  test('AUD-T01C-W12-INV017-CONCURRENCY approval and cancellation have one durable winner',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-count-lifecycle-race', code: 'W12-CLR', stock: 0, cost: 4),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 count lifecycle race',
      code: 'W12-CLR',
    );
    final session = await store.inventory.createInventoryCountSession(
      warehouseId: warehouse.id,
    );
    await store.inventory.countInventoryLine(
      sessionId: session.id,
      productId: 'w12-count-lifecycle-race',
      countedQty: 5,
    );

    final outcomes = await Future.wait<bool>(<Future<bool>>[
      _completes(store.inventory.approveInventoryCount(session.id)),
      _completes(store.inventory.cancelInventoryCount(session.id)),
    ]);
    expect(outcomes.where((value) => value).length, 1);
    expect(outcomes.where((value) => !value).length, 1);

    final persisted = (await BusinessSqliteStore.readInventoryCounts(
      SqliteMigrationManager.database!,
    )).singleWhere((item) => item.id == session.id);
    expect(persisted.status, anyOf('approved', 'cancelled'));
    final movementCount = await _countRows(
      'stock_movements',
      "reference_id = ? AND movement_type = 'count_adjustment' AND deleted_at = ''",
      <Variable<Object>>[Variable<String>(session.id)],
    );
    final journalCount = await _countRows(
      'journal_entries',
      "reference_type = 'inventory_count' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
      <Variable<Object>>[Variable<String>(session.id)],
    );
    if (persisted.status == 'approved') {
      expect(movementCount, 1);
      expect(journalCount, 1);
      expect(await _warehouseQuantity(store, 'w12-count-lifecycle-race', warehouse.id), 5);
    } else {
      expect(movementCount, 0);
      expect(journalCount, 0);
      expect(await _warehouseQuantity(store, 'w12-count-lifecycle-race', warehouse.id), 0);
    }
  });

  test('AUD-T01C-W12-017 concurrent transfer orders conserve both warehouse totals',
      () async {
    // AUD-T01C-W12-INV018-CONCURRENCY
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-order-race', code: 'W12-OR', stock: 0),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 concurrent order source',
      code: 'W12-OS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 concurrent order destination',
      code: 'W12-OD',
    );
    await store.inventory.adjustStock(
      productId: 'w12-order-race',
      warehouseId: source.id,
      quantityDelta: 10,
      reason: 'concurrent transfer fixture',
    );
    final orders = await Future.wait<WarehouseTransferOrder>(<Future<WarehouseTransferOrder>>[
      store.inventory.createWarehouseTransferOrder(
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(productId: 'w12-order-race', productName: 'Order race', quantity: 2),
        ],
      ),
      store.inventory.createWarehouseTransferOrder(
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(productId: 'w12-order-race', productName: 'Order race', quantity: 3),
        ],
      ),
    ]);
    expect(orders.map((order) => order.id).toSet().length, 2);
    expect(await _warehouseQuantity(store, 'w12-order-race', source.id), 5);
    expect(await _warehouseQuantity(store, 'w12-order-race', destination.id), 5);
    expect(await store.inventory.totalStockFromSqlite('w12-order-race'), 10);
  });

  test('AUD-T01C-W12-018 concurrent individual transfers persist separate destinations',
      () async {
    // AUD-T01C-W12-INV019-CONCURRENCY
    // AUD-T01C-W12-INV019-RESTART
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-stock-race', code: 'W12-SR', stock: 0),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 single transfer source',
      code: 'W12-SS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final firstDestination = await store.inventory.createWarehouse(
      name: 'W12 first destination',
      code: 'W12-SD1',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final secondDestination = await store.inventory.createWarehouse(
      name: 'W12 second destination',
      code: 'W12-SD2',
    );
    await store.inventory.adjustStock(
      productId: 'w12-stock-race',
      warehouseId: source.id,
      quantityDelta: 10,
      reason: 'concurrent individual transfer fixture',
    );
    await Future.wait<void>(<Future<void>>[
      store.inventory.transferStock(
        productId: 'w12-stock-race',
        fromWarehouseId: source.id,
        toWarehouseId: firstDestination.id,
        quantity: 2,
      ),
      store.inventory.transferStock(
        productId: 'w12-stock-race',
        fromWarehouseId: source.id,
        toWarehouseId: secondDestination.id,
        quantity: 3,
      ),
    ]);
    expect(await _warehouseQuantity(store, 'w12-stock-race', source.id), 5);
    expect(await _warehouseQuantity(store, 'w12-stock-race', firstDestination.id), 2);
    expect(await _warehouseQuantity(store, 'w12-stock-race', secondDestination.id), 3);
    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(
      await restarted.inventory.warehouseStockFromSqlite(
        'w12-stock-race',
        warehouseId: source.id,
      ),
      5,
    );
    expect(
      await restarted.inventory.warehouseStockFromSqlite(
        'w12-stock-race',
        warehouseId: firstDestination.id,
      ),
      2,
    );
    expect(
      await restarted.inventory.warehouseStockFromSqlite(
        'w12-stock-race',
        warehouseId: secondDestination.id,
      ),
      3,
    );
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  test('AUD-T01C-W12-019 single transfer enforces permission and rejects invalid quantity atomically',
      () async {
    // AUD-T01C-W12-INV019-PERMISSIONS
    // AUD-T01C-W12-INV019-FAILURE_ATOMICITY
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-single-transfer', code: 'W12-ST', stock: 0),
    );
    final source = await store.inventory.createWarehouse(
      name: 'W12 single source',
      code: 'W12-STS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(
      name: 'W12 single destination',
      code: 'W12-STD',
    );
    await store.inventory.adjustStock(
      productId: 'w12-single-transfer',
      warehouseId: source.id,
      quantityDelta: 3,
      reason: 'single transfer opening balance',
    );

    await _denyInventoryOperations(store);
    await expectLater(
      store.inventory.transferStock(
        productId: 'w12-single-transfer',
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        quantity: 1,
      ),
      throwsStateError,
    );
    expect(await _warehouseQuantity(store, 'w12-single-transfer', source.id), 3);
    expect(await _warehouseQuantity(store, 'w12-single-transfer', destination.id), 0);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-single-transfer-manager',
        fullName: 'W12 Single Transfer Manager',
        username: 'w12-single-transfer-manager',
        passwordHash: '',
        roleId: 'w12-single-transfer-manager',
        extraPermissions: <String>{AppPermission.inventoryWarehousesManage},
      ),
      currentRole: 'W12 Single Transfer Manager',
      permissions: <String>{AppPermission.inventoryWarehousesManage},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.transferStock(
        productId: 'w12-single-transfer',
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        quantity: -0.01,
      ),
      throwsArgumentError,
    );
    expect(await _warehouseQuantity(store, 'w12-single-transfer', source.id), 3);
    expect(await _warehouseQuantity(store, 'w12-single-transfer', destination.id), 0);
    expect(
      await _countRows(
        'stock_movements',
        "product_id = ? AND movement_type IN ('transfer_in', 'transfer_out') AND deleted_at = ''",
        <Variable<Object>>[Variable<String>('w12-single-transfer')],
      ),
      0,
    );
  });



  // AUD-T01C-M02-W3-INV017-FAILURE_ATOMICITY
  test('AUD-T01C-M02-W3-INV017-FAILURE_ATOMICITY failed cancel write exposes app and SQLite state split',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w3-cancel-failure-product', code: 'W3-CF', stock: 0),
    );
    final session = await store.inventory.createInventoryCountSession();
    await store.inventory.countInventoryLine(
      sessionId: session.id,
      productId: 'w3-cancel-failure-product',
      countedQty: 4,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w3-cancel-failure-manager',
        fullName: 'W3 Cancel Failure Manager',
        username: 'w3-cancel-failure-manager',
        passwordHash: '',
        roleId: 'w3-cancel-failure-manager',
        extraPermissions: <String>{AppPermission.inventoryCountsManage},
      ),
      currentRole: 'W3 Cancel Failure Manager',
      permissions: <String>{AppPermission.inventoryCountsManage},
      rememberLogin: false,
    );
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER w3_reject_inventory_count_cancel
      BEFORE INSERT ON inventory_counts
      WHEN NEW.status = 'cancelled'
      BEGIN SELECT RAISE(ABORT, 'W3 injected inventory-count cancel failure'); END
      ''');
    try {
      await expectLater(
        store.inventory.cancelInventoryCount(session.id),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W3 injected inventory-count cancel failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w3_reject_inventory_count_cancel');
    }
    final durable = (await BusinessSqliteStore.readInventoryCounts(db))
        .singleWhere((item) => item.id == session.id);
    final inMemory = store.inventory.inventoryCountSessions
        .singleWhere((item) => item.id == session.id);
    expect(durable.status, 'open');
    expect(durable.lines.single.countedQty, 4);
    expect(inMemory.status, 'cancelled');
  });

}
