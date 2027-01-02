import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/core/localization/localized_domain_exception.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/stock_transaction_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/stock_movement.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/warehouse.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';
import 'package:ventio/models/user_role.dart';

AppStore? _activePhase5SqliteStoreForTesting;

Future<void> _shutdownActivePhase5SqliteStoreForTesting() async {
  final previous = _activePhase5SqliteStoreForTesting;
  if (previous == null) return;
  _activePhase5SqliteStoreForTesting = null;
  await previous.runtime.prepareForShutdown();
  previous.dispose();
  await LocalDatabaseService.flushPendingWrites();
  await Future<void>.delayed(Duration.zero);
}

Future<void> shutdownPhase5SqliteStoreForTesting() async {
  await _shutdownActivePhase5SqliteStoreForTesting();
  await LocalDatabaseService.resetForTesting();
}

Product phase5Product({
  String id = 'p1',
  String code = 'P001',
  String name = 'Coffee',
  double stock = 10,
  double price = 12,
  double cost = 7,
}) {
  return Product(
    id: id,
    name: name,
    code: code,
    price: price,
    cost: cost,
    stock: stock,
    category: 'Drinks',
  );
}

Future<AppStore> readyPhase5SqliteStore() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(const <String, Object>{});
  final secureStorageChannel =
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final secureStorage = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async {
    switch (call.method) {
      case 'read':
        return secureStorage[call.arguments['key'] as String];
      case 'write':
        secureStorage[call.arguments['key'] as String] =
            call.arguments['value'] as String? ?? '';
        return null;
      case 'delete':
        secureStorage.remove(call.arguments['key'] as String);
        return null;
      case 'containsKey':
        return secureStorage.containsKey(call.arguments['key'] as String);
      case 'readAll':
        return secureStorage;
      case 'deleteAll':
        secureStorage.clear();
        return null;
      default:
        return null;
    }
  });

  LocalDatabaseService.clearInMemoryStoreForTesting();
  await _shutdownActivePhase5SqliteStoreForTesting();
  await LocalDatabaseService.resetForTesting();
  await SqliteMigrationManager.initializeFreshSqlite();
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
  final db = SqliteMigrationManager.database!;
  await db.initializeFoundation();
  await db.transaction(() async {
    // The Phase 5 helper intentionally starts each test from a financially
    // clean fixture. Unified Batch semantic-account reconciliation compares
    // physical valuation to the inventory GL, so retaining journal rows while
    // deleting inventory would manufacture a false mismatch between tests.
    await db.customStatement('DELETE FROM journal_lines');
    await db.customStatement('DELETE FROM journal_entries');
    await db.customStatement('DELETE FROM account_transactions');
    await db.customStatement(
      "UPDATE accounts SET is_postable = 1 "
      "WHERE id IN ('acc_inventory', 'acc_inventory_raw', "
      "'acc_inventory_wip', 'acc_inventory_finished', "
      "'acc_inventory_merchandise')",
    );
    await db.customStatement('DELETE FROM sale_item_batch_allocations');
    await db.customStatement('DELETE FROM purchase_item_batch_allocations');
    await db.customStatement('DELETE FROM inventory_batch_balances');
    await db.customStatement('DELETE FROM inventory_deficit_settlements');
    await db.customStatement('DELETE FROM inventory_stock_deficits');
    await db.customStatement('DELETE FROM inventory_batches');
    await db.customStatement('DELETE FROM unified_batch_cutovers');
    await db.customStatement('DELETE FROM purchase_items');
    await db.customStatement('DELETE FROM purchases');
    await db.customStatement('DELETE FROM manufacturing_orders');
    await db.customStatement('DELETE FROM bill_of_materials_lines');
    await db.customStatement('DELETE FROM bill_of_materials');
    await db.customStatement('DELETE FROM stock_movements');
    await db.customStatement('DELETE FROM warehouse_inventory');
    await db.customStatement('DELETE FROM stock_operations');
    await db.customStatement('DELETE FROM sync_events');
    await db.customStatement('DELETE FROM pending_sync_changes');
    await db.customStatement('DELETE FROM sync_queue');
    await db.customStatement('DELETE FROM products');
    await db.customStatement('DELETE FROM warehouses');
  });

  final store = AppStore();
  await store.runtime.initialize();
  await store.security.recoverOnlineStoreOwnerIdentity(
    storeId: 'ST-PHASE5',
    branchId: 'BR-PHASE5',
    storeName: 'Phase 5 Store',
    username: 'owner',
    password: 'OwnerPass123',
    deviceRole: DeviceRole.host,
    syncMode: SyncMode.localOnly,
  );
  expect(await store.security.login('owner', 'OwnerPass123'), isTrue);
  await store.security.applySessionUser(
    activeUser: store.security.activeUser!,
    currentRole: 'Admin',
    permissions: Set<String>.from(AppPermission.all),
    rememberLogin: true,
  );
  await store.runtime.ensureHeavyDataLoaded(failOnError: true);
  _activePhase5SqliteStoreForTesting = store;
  return store;
}

Future<double> sqliteWarehouseQuantity({
  required String productId,
  required String warehouseId,
  required String storeId,
}) async {
  final db = SqliteMigrationManager.database;
  expect(db != null, isTrue);
  final rows = await db!.customSelect(
    '''
    SELECT COALESCE(SUM(quantity), 0) AS quantity
    FROM warehouse_inventory
    WHERE store_id = ? AND warehouse_id = ? AND product_id = ?
    ''',
    variables: <Variable<Object>>[
      Variable<String>(storeId),
      Variable<String>(warehouseId),
      Variable<String>(productId),
    ],
  ).get();
  return (rows.first.data['quantity'] as num? ?? 0).toDouble();
}

void main() {
  test('F00 delta outbox rollback, same-envelope replay and sequence high-water',
      () async {
    await readyPhase5SqliteStore();
    addTearDown(shutdownPhase5SqliteStoreForTesting);
    final db = SqliteMigrationManager.database!;
    final before = int.parse(await SyncSqliteStore.readSyncSequence(db));
    final next = before + 10;
    final now = DateTime.utc(2027, 1, 2);
    final change = SyncChange(
      id: 'f00-delta-event', entityType: 'f00_fixture',
      entityId: 'f00-delta-entity', operation: 'create',
      deviceId: 'f00-fixture-device', createdAt: now,
      payload: const <String, dynamic>{'id': 'f00-delta-entity'},
      sequence: next,
    );
    final queue = SyncQueueItem(
      id: 'f00-delta-queue', changeId: change.id, target: 'host',
      status: 'pending', attempts: 0, createdAt: now, updatedAt: now,
    );
    Future<int> count(String sql) async =>
        (await db.customSelect(sql).getSingle()).read<int>('n');
    Future<void> flush(int sequence) =>
        LocalDatabaseService.commitSyncStateWithValues(
          changeUpserts: [change],
          queueUpserts: [queue],
          scalarValues: {SyncSqliteStore.syncSequenceKey: sequence.toString()},
          preserveSequenceHighWater: true,
        );
    await db.customStatement("""
      CREATE TEMP TRIGGER f00_fail_queue BEFORE INSERT ON sync_queue
      WHEN NEW.id = 'f00-delta-queue'
      BEGIN SELECT RAISE(ABORT, 'f00 injected queue failure'); END
    """);
    try {
      await expectLater(
        flush(next),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('f00 injected queue failure'))),
      );
      expect(await count("SELECT COUNT(*) AS n FROM sync_events WHERE id = 'f00-delta-event'"), 0);
      expect(await count("SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = 'f00-delta-event'"), 0);
      expect(await count("SELECT COUNT(*) AS n FROM sync_queue WHERE id = 'f00-delta-queue'"), 0);
      expect(await SyncSqliteStore.readSyncSequence(db), before.toString());
    } finally {
      await db.customStatement('DROP TRIGGER IF EXISTS f00_fail_queue');
    }
    await flush(next);
    // Replaying the identical envelope must not duplicate it or rewind the
    // durable sequence even if the retry captured an older scalar.
    await flush(before);
    expect(await count("SELECT COUNT(*) AS n FROM sync_events WHERE id = 'f00-delta-event' AND sequence = $next"), 1);
    expect(await count("SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = 'f00-delta-event'"), 1);
    expect(await count("SELECT COUNT(*) AS n FROM sync_queue WHERE id = 'f00-delta-queue' AND change_id = 'f00-delta-event'"), 1);
    expect(await SyncSqliteStore.readSyncSequence(db), next.toString());
    expect(LocalDatabaseService.getString(SyncSqliteStore.syncSequenceKey), next.toString());
  });

  group('Phase 5 manufacturing and warehouse transfers', () {
    test('manufacturing consumes raw stock and produces into target warehouse',
        () async {
      final store = await readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'raw-1', code: 'RAW-1', stock: 0, cost: 2),
      );
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'fg-1', code: 'FG-1', stock: 0, cost: 0),
      );
      final rawWarehouse =
          await store.inventory.createWarehouse(name: 'Raw', code: 'RAW');
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final finishedWarehouse =
          await store.inventory.createWarehouse(name: 'Finished', code: 'FIN');
      await store.inventory.adjustStock(
        productId: 'raw-1',
        warehouseId: rawWarehouse.id,
        quantityDelta: 10,
        reason: 'seed raw',
      );
      expect(
        await sqliteWarehouseQuantity(
          productId: 'raw-1',
          warehouseId: rawWarehouse.id,
          storeId: store.runtime.identity.storeId,
        ),
        10,
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'BOM FG',
        outputProductId: 'fg-1',
        outputQuantity: 1,
        components: const [
          BillOfMaterialsLine(
            productId: 'raw-1',
            productName: 'Raw',
            quantity: 4,
            unitCost: 2,
          ),
        ],
      );

      final order = await store.inventory.completeManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
        rawMaterialsWarehouseId: rawWarehouse.id,
        rawMaterialsWarehouseName: rawWarehouse.name,
        finishedGoodsWarehouseId: finishedWarehouse.id,
        finishedGoodsWarehouseName: finishedWarehouse.name,
      );

      expect(order.rawMaterialsWarehouseId, rawWarehouse.id);
      expect(order.finishedGoodsWarehouseId, finishedWarehouse.id);
      expect(
        await sqliteWarehouseQuantity(
          productId: 'raw-1',
          warehouseId: rawWarehouse.id,
          storeId: store.runtime.identity.storeId,
        ),
        6,
      );
      expect(
        await sqliteWarehouseQuantity(
          productId: 'fg-1',
          warehouseId: finishedWarehouse.id,
          storeId: store.runtime.identity.storeId,
        ),
        1,
      );
      expect(store.inventory.stockForWarehouse('raw-1', rawWarehouse.id), 6);
      expect(
          store.inventory.stockForWarehouse('fg-1', finishedWarehouse.id), 1);
      expect(
        store.inventory.stockMovements
            .where((m) => m.movementGroupId == order.id)
            .length,
        2,
      );
    });

    test(
        'manufacturing uses physical batches then a costed deficit when negative stock is allowed',
        () async {
      final store = await readyPhase5SqliteStore();
      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(allowNegativeStock: true),
      );
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'raw-neg', code: 'RAW-NEG', stock: 0, cost: 2),
      );
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'fg-neg', code: 'FG-NEG', stock: 0, cost: 0),
      );
      final rawWarehouse = await store.inventory
          .createWarehouse(name: 'Raw Negative', code: 'RAWN');
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final finishedWarehouse = await store.inventory
          .createWarehouse(name: 'Finished Negative', code: 'FINN');
      final bom = await store.inventory.createBillOfMaterials(
        name: 'BOM Negative FG',
        outputProductId: 'fg-neg',
        outputQuantity: 1,
        components: const [
          BillOfMaterialsLine(
            productId: 'raw-neg',
            productName: 'Raw Negative',
            quantity: 5.1,
            unitCost: 2,
          ),
        ],
      );

      await store.inventory.adjustStock(
        productId: 'raw-neg',
        warehouseId: rawWarehouse.id,
        quantityDelta: 5,
        reason: 'seed partial raw stock',
      );

      final order = await store.inventory.completeManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
        rawMaterialsWarehouseId: rawWarehouse.id,
        rawMaterialsWarehouseName: rawWarehouse.name,
        finishedGoodsWarehouseId: finishedWarehouse.id,
        finishedGoodsWarehouseName: finishedWarehouse.name,
      );

      expect(order.totalMaterialCost, closeTo(10.2, 0.000001));
      expect(order.actualUnitCost, closeTo(10.2, 0.000001));
      expect(
        await sqliteWarehouseQuantity(
          productId: 'raw-neg',
          warehouseId: rawWarehouse.id,
          storeId: store.runtime.identity.storeId,
        ),
        closeTo(-0.1, 0.000001),
      );
      expect(
        await sqliteWarehouseQuantity(
          productId: 'fg-neg',
          warehouseId: finishedWarehouse.id,
          storeId: store.runtime.identity.storeId,
        ),
        closeTo(1, 0.000001),
      );
      final db = SqliteMigrationManager.database!;
      final deficit = await db.customSelect(
        '''
        SELECT quantity_open, provisional_unit_cost
        FROM inventory_stock_deficits
        WHERE store_id = ? AND warehouse_id = ? AND product_id = ?
          AND status = 'open'
        LIMIT 1
        ''',
        variables: <Variable<Object>>[
          Variable<String>(store.runtime.identity.storeId),
          Variable<String>(rawWarehouse.id),
          const Variable<String>('raw-neg'),
        ],
      ).getSingle();
      expect(
        (deficit.data['quantity_open'] as num).toDouble(),
        closeTo(0.1, 0.000001),
      );
      expect(
        (deficit.data['provisional_unit_cost'] as num).toDouble(),
        closeTo(2, 0.000001),
      );
      final deficitMovement = store.inventory.stockMovements.firstWhere(
        (movement) =>
            movement.movementGroupId == order.id &&
            movement.type == 'manufacturing_consume' &&
            movement.batchId.startsWith('deficit:'),
      );
      expect(deficitMovement.batchId, startsWith('deficit:'));
    });

    test(
        'manufacturing repairs an untouched zero-cost inventory-count batch before consumption',
        () async {
      final store = await readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'raw-zero-count', code: 'RAW-ZC', stock: 0, cost: 2),
      );
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'fg-zero-count', code: 'FG-ZC', stock: 0, cost: 0),
      );
      final rawWarehouse = await store.inventory
          .createWarehouse(name: 'Raw Zero Count', code: 'RZC');
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final finishedWarehouse = await store.inventory
          .createWarehouse(name: 'Finished Zero Count', code: 'FZC');
      final bom = await store.inventory.createBillOfMaterials(
        name: 'BOM Zero Count Repair',
        outputProductId: 'fg-zero-count',
        outputQuantity: 1,
        components: const [
          BillOfMaterialsLine(
            productId: 'raw-zero-count',
            productName: 'Raw Zero Count',
            quantity: 0.48,
            unitCost: 0,
          ),
        ],
      );

      // Simulate a historical inventory-count overage that was posted while no
      // cost reference existed. The Product reference cost (2.00) represents a
      // later user correction, exactly like the production regression.
      final db = SqliteMigrationManager.database!;
      final now = DateTime.utc(2026, 9, 16, 8);
      final nowText = now.toIso8601String();
      final storeId = store.runtime.identity.storeId;
      final branchId = store.runtime.identity.branchId;
      const batchId = 'count-zero-batch';
      await db.transaction(() async {
        await db.customStatement(
          '''
          INSERT INTO warehouse_inventory
            (id, store_id, branch_id, warehouse_id, product_id, quantity,
             version, created_at, updated_at, device_id, sync_status,
             last_modified_by_device_id)
          VALUES (?, ?, ?, ?, ?, 0.5, 1, ?, ?, 'test', 'pending', 'test')
          ''',
          <Object?>[
            'wi-zero-count',
            storeId,
            branchId,
            rawWarehouse.id,
            'raw-zero-count',
            nowText,
            nowText,
          ],
        );
        await db.customStatement(
          '''
          INSERT INTO inventory_batches
            (id, product_id, product_name, status, source_type, source_id,
             store_id, branch_id, created_at, updated_at, device_id,
             last_modified_by_device_id, sync_status, version, source_line_id,
             unit_cost, initial_quantity, cost_currency, exchange_rate,
             received_at)
          VALUES (?, 'raw-zero-count', 'Raw Zero Count', 'active',
                  'inventory_count', 'count-zero', ?, ?, ?, ?, 'test', 'test',
                  'pending', 1, 'count-zero:line', 0, 0.5, 'USD', 1, ?)
          ''',
          <Object?>[batchId, storeId, branchId, nowText, nowText, nowText],
        );
        await db.customStatement(
          '''
          INSERT INTO inventory_batch_balances
            (id, batch_id, product_id, warehouse_id, store_id, branch_id,
             quantity, reserved_quantity, version, created_at, updated_at,
             device_id, last_modified_by_device_id, sync_status)
          VALUES (?, ?, 'raw-zero-count', ?, ?, ?, 0.5, 0, 1, ?, ?,
                  'test', 'test', 'pending')
          ''',
          <Object?>[
            'bb-zero-count',
            batchId,
            rawWarehouse.id,
            storeId,
            branchId,
            nowText,
            nowText,
          ],
        );
        await db.customStatement(
          '''
          INSERT INTO unified_batch_cutovers
            (id, store_id, warehouse_id, product_id, cutover_at,
             opening_batch_id, opening_quantity, opening_unit_cost,
             created_at, device_id)
          VALUES (?, ?, ?, 'raw-zero-count', ?, '', 0, 0, ?, 'test')
          ''',
          <Object?>[
            '$storeId::${rawWarehouse.id}::raw-zero-count',
            storeId,
            rawWarehouse.id,
            nowText,
            nowText,
          ],
        );
        await db.customStatement(
          '''
          INSERT INTO stock_movements
            (id, entity_type, created_at, updated_at, store_id, branch_id,
             product_id, product_name, movement_type, quantity, movement_date,
             reference_id, reference_no, reason, adjustment_category,
             warehouse_id, warehouse_name, movement_group_id, document_line_id,
             idempotency_key, unit_cost, batch_id)
          VALUES ('count-zero-movement', 'stockMovement', ?, ?, ?, ?,
                  'raw-zero-count', 'Raw Zero Count', 'count_adjustment', 0.5,
                  ?, 'count-zero', 'COUNT-ZERO', 'Inventory count adjustment',
                  'stock_count_overage', ?, ?, 'count-zero', 'count-zero:line',
                  'count-zero:line', 0, ?)
          ''',
          <Object?>[
            nowText,
            nowText,
            storeId,
            branchId,
            nowText,
            rawWarehouse.id,
            rawWarehouse.name,
            batchId,
          ],
        );
      });

      final order = await store.inventory.completeManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
        rawMaterialsWarehouseId: rawWarehouse.id,
        rawMaterialsWarehouseName: rawWarehouse.name,
        finishedGoodsWarehouseId: finishedWarehouse.id,
        finishedGoodsWarehouseName: finishedWarehouse.name,
      );

      expect(order.totalMaterialCost, closeTo(0.96, 0.000001));
      final repairedBatch = await db.customSelect(
        'SELECT unit_cost FROM inventory_batches WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(batchId)],
      ).getSingle();
      expect(
        (repairedBatch.data['unit_cost'] as num).toDouble(),
        closeTo(2, 0.000001),
      );
      final revaluation = await db.customSelect(
        '''
        SELECT COUNT(*) AS c
        FROM journal_entries
        WHERE reference_type = 'inventory_batch_revaluation'
          AND reference_id LIKE ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>('%batch-cost-repair:$batchId'),
        ],
      ).getSingle();
      expect((revaluation.data['c'] as num).toInt(), 1);
      expect(
        await sqliteWarehouseQuantity(
          productId: 'raw-zero-count',
          warehouseId: rawWarehouse.id,
          storeId: storeId,
        ),
        closeTo(0.02, 0.000001),
      );
    });

    test('transfer moves stock once and keeps total quantity stable', () async {
      final store = await readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'move-1', code: 'MV-1', stock: 0, cost: 3),
      );
      final source =
          await store.inventory.createWarehouse(name: 'Source', code: 'SRC');
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final destination = await store.inventory
          .createWarehouse(name: 'Destination', code: 'DST');
      await store.inventory.adjustStock(
        productId: 'move-1',
        warehouseId: source.id,
        quantityDelta: 8,
        reason: 'seed transfer stock',
      );

      await store.inventory.transferStock(
        productId: 'move-1',
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        quantity: 5,
      );

      expect(
        await sqliteWarehouseQuantity(
          productId: 'move-1',
          warehouseId: source.id,
          storeId: store.runtime.identity.storeId,
        ),
        3,
      );
      expect(
        await sqliteWarehouseQuantity(
          productId: 'move-1',
          warehouseId: destination.id,
          storeId: store.runtime.identity.storeId,
        ),
        5,
      );
      expect(await store.inventory.totalStockFromSqlite('move-1'), 8);
    });

    test(
        'multi-product transfer order moves all lines atomically and persists order',
        () async {
      final store = await readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'bulk-1', code: 'BLK-1', stock: 0, cost: 2),
      );
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'bulk-2', code: 'BLK-2', stock: 0, cost: 4),
      );
      final source = await store.inventory
          .createWarehouse(name: 'Bulk Source', code: 'BS');
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final destination = await store.inventory
          .createWarehouse(name: 'Bulk Destination', code: 'BD');
      await store.inventory.adjustStock(
        productId: 'bulk-1',
        warehouseId: source.id,
        quantityDelta: 10,
        reason: 'seed bulk 1',
      );
      await store.inventory.adjustStock(
        productId: 'bulk-2',
        warehouseId: source.id,
        quantityDelta: 20,
        reason: 'seed bulk 2',
      );

      final order = await store.inventory.createWarehouseTransferOrder(
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        notes: 'truck load',
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(
            productId: 'bulk-1',
            productName: 'Coffee',
            quantity: 3,
          ),
          WarehouseTransferOrderItem(
            productId: 'bulk-2',
            productName: 'Coffee',
            quantity: 7,
          ),
        ],
      );

      expect(order.items.length, 2);
      expect(order.totalUnits, 10);
      expect(
        order.items.map((item) => (item.productId, item.quantity)),
        unorderedEquals([
          ('bulk-1', 3.0),
          ('bulk-2', 7.0),
        ]),
      );
      expect(
          await sqliteWarehouseQuantity(
            productId: 'bulk-1',
            warehouseId: source.id,
            storeId: store.runtime.identity.storeId,
          ),
          7);
      expect(
          await sqliteWarehouseQuantity(
            productId: 'bulk-1',
            warehouseId: destination.id,
            storeId: store.runtime.identity.storeId,
          ),
          3);
      expect(
          await sqliteWarehouseQuantity(
            productId: 'bulk-2',
            warehouseId: source.id,
            storeId: store.runtime.identity.storeId,
          ),
          13);
      expect(
          await sqliteWarehouseQuantity(
            productId: 'bulk-2',
            warehouseId: destination.id,
            storeId: store.runtime.identity.storeId,
          ),
          7);
      final persisted = await store.inventory.recentTransferOrders();
      expect(persisted.any((item) => item.id == order.id), isTrue);
      final movements = store.inventory.stockMovements
          .where((movement) => movement.movementGroupId == order.id)
          .toList();
      expect(movements.length, 4);
    });

    test(
        'multi-product transfer order rolls back every line when one item is insufficient',
        () async {
      final store = await readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'rollback-1', code: 'RB-1', stock: 0, cost: 2),
      );
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'rollback-2', code: 'RB-2', stock: 0, cost: 4),
      );
      final source = await store.inventory
          .createWarehouse(name: 'Rollback Source', code: 'RS');
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final destination = await store.inventory
          .createWarehouse(name: 'Rollback Destination', code: 'RD');
      await store.inventory.adjustStock(
        productId: 'rollback-1',
        warehouseId: source.id,
        quantityDelta: 10,
        reason: 'seed rollback 1',
      );
      await store.inventory.adjustStock(
        productId: 'rollback-2',
        warehouseId: source.id,
        quantityDelta: 2,
        reason: 'seed rollback 2',
      );

      await expectLater(
        store.inventory.createWarehouseTransferOrder(
          fromWarehouseId: source.id,
          toWarehouseId: destination.id,
          items: const <WarehouseTransferOrderItem>[
            WarehouseTransferOrderItem(
              productId: 'rollback-1',
              productName: 'Coffee',
              quantity: 3,
            ),
            WarehouseTransferOrderItem(
              productId: 'rollback-2',
              productName: 'Coffee',
              quantity: 5,
            ),
          ],
        ),
        throwsA(isA<LocalizedDomainException>()),
      );

      expect(
          await sqliteWarehouseQuantity(
            productId: 'rollback-1',
            warehouseId: source.id,
            storeId: store.runtime.identity.storeId,
          ),
          10);
      expect(
          await sqliteWarehouseQuantity(
            productId: 'rollback-1',
            warehouseId: destination.id,
            storeId: store.runtime.identity.storeId,
          ),
          0);
      expect(
          await sqliteWarehouseQuantity(
            productId: 'rollback-2',
            warehouseId: source.id,
            storeId: store.runtime.identity.storeId,
          ),
          2);
      expect(
          await sqliteWarehouseQuantity(
            productId: 'rollback-2',
            warehouseId: destination.id,
            storeId: store.runtime.identity.storeId,
          ),
          0);
    });

    test('duplicate transfer replay does not double apply', () async {
      final store = await readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'dup-1', code: 'DP-1', stock: 0, cost: 3),
      );
      final source =
          await store.inventory.createWarehouse(name: 'Source', code: 'SRC');
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final destination = await store.inventory
          .createWarehouse(name: 'Destination', code: 'DST');
      final db = SqliteMigrationManager.database!;
      final service = StockTransactionService(
        db,
        deviceId: store.runtime.identity.deviceId,
        defaultStoreId: store.runtime.identity.storeId,
        defaultBranchId: store.runtime.identity.branchId,
      );
      // This is a StockTransactionService idempotency contract. Seed the same
      // low-level warehouse ledger that the service owns instead of using
      // AppStore.adjustStock(), which also creates Unified Batch balances.
      await service.applyDelta(
        storeId: store.runtime.identity.storeId,
        warehouseId: source.id,
        productId: 'dup-1',
        delta: 6,
        branchId: store.runtime.identity.branchId,
        deviceId: store.runtime.identity.deviceId,
        lastModifiedByDeviceId: store.runtime.identity.deviceId,
      );
      final now = DateTime.now();
      final transferId = 'transfer-phase5-${now.microsecondsSinceEpoch}';
      final movements = <StockMovement>[
        StockMovement(
          id: '$transferId-dup-1-transfer-out',
          productId: 'dup-1',
          productName: 'Coffee',
          type: 'transfer_out',
          quantity: -4,
          date: now,
          referenceId: transferId,
          referenceNo: 'TR-$transferId',
          reason: 'Transfer out',
          warehouseId: source.id,
          warehouseName: source.name,
          movementGroupId: transferId,
          documentLineId: '$transferId-line-out',
          idempotencyKey: '$transferId:transfer:out',
          unitCost: 3,
          createdAt: now,
          updatedAt: now,
          deviceId: store.runtime.identity.deviceId,
          storeId: store.runtime.identity.storeId,
          branchId: store.runtime.identity.branchId,
          lastModifiedByDeviceId: store.runtime.identity.deviceId,
        ),
        StockMovement(
          id: '$transferId-dup-1-transfer-in',
          productId: 'dup-1',
          productName: 'Coffee',
          type: 'transfer_in',
          quantity: 4,
          date: now,
          referenceId: transferId,
          referenceNo: 'TR-$transferId',
          reason: 'Transfer in',
          warehouseId: destination.id,
          warehouseName: destination.name,
          movementGroupId: transferId,
          documentLineId: '$transferId-line-in',
          idempotencyKey: '$transferId:transfer:in',
          unitCost: 3,
          createdAt: now,
          updatedAt: now,
          deviceId: store.runtime.identity.deviceId,
          storeId: store.runtime.identity.storeId,
          branchId: store.runtime.identity.branchId,
          lastModifiedByDeviceId: store.runtime.identity.deviceId,
        ),
      ];

      await service.recordMovementsAtomically(
        operationType: 'warehouse_transfer',
        documentType: 'stock_transfer',
        documentId: transferId,
        movementGroupId: transferId,
        idempotencyKey: '$transferId:warehouse_transfer',
        movements: movements,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.runtime.identity.deviceId,
      );
      await service.recordMovementsAtomically(
        operationType: 'warehouse_transfer',
        documentType: 'stock_transfer',
        documentId: transferId,
        movementGroupId: transferId,
        idempotencyKey: '$transferId:warehouse_transfer',
        movements: movements,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.runtime.identity.deviceId,
      );

      expect(
        await sqliteWarehouseQuantity(
          productId: 'dup-1',
          warehouseId: source.id,
          storeId: store.runtime.identity.storeId,
        ),
        2,
      );
      expect(
        await sqliteWarehouseQuantity(
          productId: 'dup-1',
          warehouseId: destination.id,
          storeId: store.runtime.identity.storeId,
        ),
        4,
      );
    });

    test('legacy manufacturing defaults to main warehouse', () async {
      final store = await readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'legacy-raw-1', code: 'LRAW-1', stock: 0, cost: 2),
      );
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'legacy-mfg-1', code: 'LMFG-1', stock: 0, cost: 2),
      );
      await store.inventory.adjustStock(
        productId: 'legacy-raw-1',
        warehouseId: Warehouse.defaultId,
        quantityDelta: 1,
        reason: 'seed main',
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'Legacy BOM',
        outputProductId: 'legacy-mfg-1',
        outputQuantity: 1,
        components: const [
          BillOfMaterialsLine(
            productId: 'legacy-raw-1',
            productName: 'Raw',
            quantity: 1,
            unitCost: 2,
          ),
        ],
      );
      final order = await store.inventory.completeManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
      );

      expect(order.rawMaterialsWarehouseId, Warehouse.defaultId);
      expect(order.finishedGoodsWarehouseId, Warehouse.defaultId);
    });

    test('deleting an in-progress manufacturing order persists the delete',
        () async {
      final store = await readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'delete-mfg-1', code: 'DMFG-1', stock: 0, cost: 2),
      );
      await store.catalog.addOrUpdateProduct(
        phase5Product(id: 'delete-raw-1', code: 'DRAW-1', stock: 0, cost: 1),
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'Delete BOM',
        outputProductId: 'delete-mfg-1',
        outputQuantity: 1,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'delete-raw-1',
            productName: 'Raw',
            quantity: 1,
            unitCost: 1,
          ),
        ],
      );
      final order = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
      );

      await store.inventory.deleteManufacturingOrder(order.id);

      expect(
          store.inventory.manufacturingOrders
              .any((item) => item.id == order.id),
          isFalse);
      final db = SqliteMigrationManager.database;
      expect(db, isNotNull);
      final rows = await db!.customSelect(
        'SELECT deleted_at FROM manufacturing_orders WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(order.id)],
      ).get();
      expect(rows.single.read<String>('deleted_at'), isNotEmpty);
    });
  });
}
