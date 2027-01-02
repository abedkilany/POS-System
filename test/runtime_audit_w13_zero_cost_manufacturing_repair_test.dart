import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _count(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<void> _seedZeroCostBatch({
  required AppStore store,
  required String productId,
  required String warehouseId,
  required String warehouseName,
  required String batchId,
}) async {
  final db = SqliteMigrationManager.database!;
  final nowText = DateTime.utc(2026, 9, 16, 8).toIso8601String();
  final storeId = store.runtime.identity.storeId;
  final branchId = store.runtime.identity.branchId;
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
        '$batchId-inventory',
        storeId,
        branchId,
        warehouseId,
        productId,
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
         unit_cost, initial_quantity, cost_currency, exchange_rate, received_at)
      VALUES (?, ?, 'W13 zero-cost input', 'active', 'inventory_count',
              '$batchId-count', ?, ?, ?, ?, 'test', 'test', 'pending', 1,
              '$batchId-line', 0, 0.5, 'USD', 1, ?)
      ''',
      <Object?>[
        batchId,
        productId,
        storeId,
        branchId,
        nowText,
        nowText,
        nowText,
      ],
    );
    await db.customStatement(
      '''
      INSERT INTO inventory_batch_balances
        (id, batch_id, product_id, warehouse_id, store_id, branch_id,
         quantity, reserved_quantity, version, created_at, updated_at,
         device_id, last_modified_by_device_id, sync_status)
      VALUES (?, ?, ?, ?, ?, ?, 0.5, 0, 1, ?, ?, 'test', 'test', 'pending')
      ''',
      <Object?>[
        '$batchId-balance',
        batchId,
        productId,
        warehouseId,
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
      VALUES (?, ?, ?, ?, ?, '', 0, 0, ?, 'test')
      ''',
      <Object?>[
        '$storeId::$warehouseId::$productId',
        storeId,
        warehouseId,
        productId,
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
      VALUES (?, 'stockMovement', ?, ?, ?, ?, ?, 'W13 zero-cost input',
              'count_adjustment', 0.5, ?, ?, 'W13-COUNT', 'seed count',
              'stock_count_overage', ?, ?, ?, ?, ?, 0, ?)
      ''',
      <Object?>[
        '$batchId-movement',
        nowText,
        nowText,
        storeId,
        branchId,
        productId,
        nowText,
        '$batchId-count',
        warehouseId,
        warehouseName,
        '$batchId-count',
        '$batchId-line',
        '$batchId-line',
        batchId,
      ],
    );
  });
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-W13-AUX-081-INVALID_BOUNDARY
  // AUD-T01C-W13-AUX-081-PERMISSIONS
  // AUD-T01C-W13-AUX-081-CONCURRENCY
  // AUD-T01C-W13-AUX-081-FAILURE_ATOMICITY
  // AUD-T01C-W13-AUX-081-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-AUX-081-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-AUX-081-REVERSAL
  // AUD-T01C-W13-AUX-081-SYNC
  // AUD-T01C-W13-AUX-081-RESTART
  test('zero-cost input repair rolls back on failure, repairs once, and reverses stock once',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const rawId = 'w13-zero-cost-raw';
    const finishedId = 'w13-zero-cost-finished';
    const batchId = 'w13-zero-cost-batch';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: rawId,
        code: 'W13-ZERO-RAW',
        name: 'W13 zero-cost raw',
        stock: 0,
        cost: 2,
      ),
    );
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: finishedId,
        code: 'W13-ZERO-FG',
        name: 'W13 zero-cost output',
        stock: 0,
        cost: 0,
      ),
    );
    final rawWarehouse = await store.inventory.createWarehouse(
      name: 'W13 zero-cost raw warehouse',
      code: 'W13-ZCR',
    );
    final finishedWarehouse = await store.inventory.createWarehouse(
      name: 'W13 zero-cost finished warehouse',
      code: 'W13-ZCF',
    );
    final bom = await store.inventory.createBillOfMaterials(
      name: 'W13 zero-cost repair recipe',
      outputProductId: finishedId,
      outputQuantity: 1,
      components: const <BillOfMaterialsLine>[
        BillOfMaterialsLine(
          productId: rawId,
          productName: 'stale W13 line name',
          quantity: 0.48,
          unitCost: 0,
        ),
      ],
    );
    await _seedZeroCostBatch(
      store: store,
      productId: rawId,
      warehouseId: rawWarehouse.id,
      warehouseName: rawWarehouse.name,
      batchId: batchId,
    );
    final order = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 1,
      rawMaterialsWarehouseId: rawWarehouse.id,
      finishedGoodsWarehouseId: finishedWarehouse.id,
    );
    final db = SqliteMigrationManager.database!;
    await expectLater(
      store.inventory.finishManufacturingOrder(
        orderId: order.id,
        actualQuantity: 0,
      ),
      throwsArgumentError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-zero-viewer',
        fullName: 'W13 Viewer',
        username: 'w13-zero-viewer',
        passwordHash: '',
        roleId: 'w13-zero-read-only',
      ),
      currentRole: 'w13-zero-read-only',
      permissions: <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.finishManufacturingOrder(
        orderId: order.id,
        actualQuantity: 1,
      ),
      throwsStateError,
    );
    expect(
      (await db.customSelect(
        'SELECT unit_cost FROM inventory_batches WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(batchId)],
      ).getSingle()).data['unit_cost'],
      0,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-admin',
        fullName: 'W13 Admin',
        username: 'w13-admin',
        passwordHash: '',
        roleId: 'admin',
      ),
      currentRole: 'Admin',
      permissions: Set<String>.from(AppPermission.all),
      rememberLogin: false,
    );

    await db.customStatement('''
      CREATE TEMP TRIGGER w13_reject_zero_cost_completion
      BEFORE INSERT ON journal_entries
      WHEN NEW.reference_type = 'manufacturing_order'
      BEGIN SELECT RAISE(ABORT, 'W13 injected manufacturing journal failure'); END
      ''');
    try {
      await expectLater(
        store.inventory.finishManufacturingOrder(
          orderId: order.id,
          actualQuantity: 1,
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W13 injected manufacturing journal failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w13_reject_zero_cost_completion');
    }
    expect(
      (await db.customSelect(
        'SELECT unit_cost FROM inventory_batches WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(batchId)],
      ).getSingle()).data['unit_cost'],
      0,
    );
    expect(
      (await db.customSelect(
        'SELECT status FROM manufacturing_orders WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(order.id)],
      ).getSingle()).data['status'],
      'in_progress',
    );

    await Future.wait(<Future<ManufacturingOrder>>[
      store.inventory.finishManufacturingOrder(
        orderId: order.id,
        actualQuantity: 1,
      ),
      store.inventory.finishManufacturingOrder(
        orderId: order.id,
        actualQuantity: 1,
      ),
    ]);
    final repaired = await db.customSelect(
      'SELECT unit_cost FROM inventory_batches WHERE id = ?',
      variables: const <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(repaired.data['unit_cost'], 2);
    final revaluationCount = await _count(
      'journal_entries',
      "reference_type = 'inventory_batch_revaluation' AND reference_id LIKE ?",
      <Variable<Object>>[Variable<String>('%batch-cost-repair:$batchId')],
    );
    expect(revaluationCount, 1);
    expect(await store.inventory.totalStockFromSqlite(rawId), closeTo(0.02, 0.000001));
    expect(await store.inventory.totalStockFromSqlite(finishedId), 1);
    expect(
      await _count(
        'sync_events',
        "entity_type = 'manufacturing_order' AND entity_id = ? AND operation = 'complete'",
        <Variable<Object>>[Variable<String>(order.id)],
      ),
      1,
    );
    final repairedBatchEvent = await db.customSelect(
      '''
      SELECT e.payload_json, q.status
      FROM sync_events e
      JOIN pending_sync_changes p ON p.event_id = e.id
      JOIN sync_queue q ON q.change_id = e.id
      WHERE e.entity_type = 'inventory_batch' AND e.entity_id = ?
        AND e.operation = 'upsert'
      ''',
      variables: const <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    final repairedBatchPayload =
        jsonDecode(repairedBatchEvent.read<String>('payload_json'))
            as Map<String, dynamic>;
    expect(repairedBatchEvent.read<String>('status'), 'pending');
    expect(repairedBatchPayload['unitCost'], 2);
    expect(repairedBatchPayload['version'], 2);
    final replay = await store.inventory.finishManufacturingOrder(
      orderId: order.id,
      actualQuantity: 1,
    );
    expect(replay.status, 'completed');
    expect(
      await _count(
        'journal_entries',
        "reference_type = 'inventory_batch_revaluation' AND reference_id LIKE ?",
        <Variable<Object>>[Variable<String>('%batch-cost-repair:$batchId')],
      ),
      1,
    );

    final reversed = await store.inventory.reverseManufacturingOrder(
      orderId: order.id,
      reason: 'W13 zero-cost repair reversal audit',
    );
    expect(reversed.status, 'reversed');
    expect(await store.inventory.totalStockFromSqlite(rawId), 0.5);
    expect(await store.inventory.totalStockFromSqlite(finishedId), 0);
    expect(
      (await db.customSelect(
        'SELECT unit_cost FROM inventory_batches WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(batchId)],
      ).getSingle()).data['unit_cost'],
      2,
    );
    final restarted = AppStore();
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(restarted.inventory.manufacturingOrders
        .singleWhere((item) => item.id == order.id).status, 'reversed');
    expect(await restarted.inventory.totalStockFromSqlite(rawId), 0.5);
    expect(await restarted.inventory.totalStockFromSqlite(finishedId), 0);
    expect(
      (await db.customSelect(
        'SELECT unit_cost FROM inventory_batches WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(batchId)],
      ).getSingle()).data['unit_cost'],
      2,
    );
  });
}
