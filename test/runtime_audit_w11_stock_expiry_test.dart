import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/maintenance/product_cost_repair_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product_costing.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _count(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-W11-INV004-REPLAY: concurrent same adjustment posts once',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-replay-product',
        code: 'W11-REPLAY',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 replay warehouse',
      code: 'W11-RPL',
    );
    const operationId = 'AUD-T01C-W11-INV004-REPLAY';
    Future<void> adjust() => store.inventory.adjustStock(
          productId: 'w11-replay-product',
          warehouseId: warehouse.id,
          quantityDelta: 4,
          reason: 'opening count confirmed independently',
          operationReferenceId: operationId,
        );

    await Future.wait(<Future<void>>[adjust(), adjust()]);

    expect(await store.inventory.totalStockFromSqlite('w11-replay-product'), 4);
    expect(
      await _count(
        'stock_movements',
        'movement_group_id = ? AND deleted_at = ?',
        <Variable<Object>>[
          const Variable<String>(operationId),
          const Variable<String>(''),
        ],
      ),
      1,
    );
    expect(
      await _count(
        'inventory_batches',
        'source_id = ? AND deleted_at = ?',
        <Variable<Object>>[
          const Variable<String>(operationId),
          const Variable<String>(''),
        ],
      ),
      1,
    );
  });

  test('AUD-T01C-W11-INV006-007-REVERSAL: waste reversal restores stock once',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-waste-product',
        code: 'W11-WASTE',
        stock: 0,
        cost: 5,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 waste warehouse',
      code: 'W11-WST',
    );
    await store.inventory.adjustStock(
      productId: 'w11-waste-product',
      warehouseId: warehouse.id,
      quantityDelta: 7,
      reason: 'opening stock for disposal scenario',
      operationReferenceId: 'AUD-T01C-W11-INV006-OPEN',
    );
    await store.inventory.recordWasteLoss(
      productId: 'w11-waste-product',
      warehouseId: warehouse.id,
      quantity: 2,
      reason: 'two expired units',
      adjustmentCategory: 'expired',
    );
    final original = store.inventory.stockMovements.singleWhere(
      (movement) =>
          movement.productId == 'w11-waste-product' &&
          movement.type == 'waste',
    );

    expect(await store.inventory.totalStockFromSqlite('w11-waste-product'), 5);
    await store.inventory.reverseWasteLossGroup(original.id);
    expect(await store.inventory.totalStockFromSqlite('w11-waste-product'), 7);
    await expectLater(
      store.inventory.reverseWasteLossGroup(original.id),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite('w11-waste-product'), 7);
    final reversals = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT quantity, reversal_of_movement_id
      FROM stock_movements
      WHERE reversal_of_movement_id = ? AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(original.id)],
    ).get();
    expect(reversals, hasLength(1));
    expect(reversals.single.read<double>('quantity'), 2);
  });

  test('AUD-T01C-W11-INV006-POLICY: waste rejects unauthorized and boundary inputs',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-policy-product',
        code: 'W11-POLICY',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 policy warehouse',
      code: 'W11-POL',
    );
    await store.inventory.adjustStock(
      productId: 'w11-policy-product',
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'policy fixture',
      operationReferenceId: 'AUD-T01C-W11-INV006-POLICY-OPEN',
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-viewer',
        fullName: 'W11 Viewer',
        username: 'w11-viewer',
        passwordHash: '',
        roleId: 'w11-viewer-role',
      ),
      currentRole: 'w11-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.recordWasteLoss(
        productId: 'w11-policy-product',
        warehouseId: warehouse.id,
        quantity: 1,
        reason: 'not authorized',
      ),
      throwsStateError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-manager',
        fullName: 'W11 Manager',
        username: 'w11-manager',
        passwordHash: '',
        roleId: 'w11-manager-role',
      ),
      currentRole: 'w11-manager-role',
      permissions: const <String>{AppPermission.inventoryWasteManage},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.recordWasteLoss(
        productId: 'w11-policy-product',
        warehouseId: warehouse.id,
        quantity: 0,
        reason: 'zero boundary',
      ),
      throwsArgumentError,
    );
    expect(await store.inventory.totalStockFromSqlite('w11-policy-product'), 5);
    expect(
      await _count(
        'stock_movements',
        "product_id = ? AND movement_type = 'waste'",
        const <Variable<Object>>[Variable<String>('w11-policy-product')],
      ),
      0,
    );
  });

  test('AUD-T01C-W11-INV008-010-BATCH: batch status and adjustment reversal',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-batch-product',
        code: 'W11-BATCH',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 batch warehouse',
      code: 'W11-BAT',
    );
    const openingId = 'AUD-T01C-W11-INV008-OPEN';
    await store.inventory.adjustStock(
      productId: 'w11-batch-product',
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'batch status fixture',
      operationReferenceId: openingId,
    );
    final db = SqliteMigrationManager.database!;
    final batchRow = await db.customSelect(
      '''
      SELECT id, version FROM inventory_batches
      WHERE source_id = ? AND deleted_at = ''
      LIMIT 1
      ''',
      variables: const <Variable<Object>>[Variable<String>(openingId)],
    ).getSingle();
    final batchId = batchRow.read<String>('id');

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-batch-viewer',
        fullName: 'W11 Batch Viewer',
        username: 'w11-batch-viewer',
        passwordHash: '',
        roleId: 'w11-batch-viewer-role',
      ),
      currentRole: 'w11-batch-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.setExpiryBatchStatus(batchId, 'blocked'),
      throwsStateError,
    );
    final unauthorizedStatus = await db.customSelect(
      'SELECT status FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(unauthorizedStatus.read<String>('status'), 'active');
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-batch-manager',
        fullName: 'W11 Batch Manager',
        username: 'w11-batch-manager',
        passwordHash: '',
        roleId: 'w11-batch-manager-role',
      ),
      currentRole: 'w11-batch-manager-role',
      permissions: const <String>{AppPermission.inventoryCorrectionsManage},
      rememberLogin: false,
    );

    await store.inventory.setExpiryBatchStatus(batchId, 'blocked');
    final blocked = await db.customSelect(
      'SELECT status, version FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(blocked.read<String>('status'), 'blocked');
    expect(blocked.read<int>('version'), batchRow.read<int>('version') + 1);
    final statusSyncEvent = await db.customSelect(
      '''
      SELECT operation, payload_json FROM sync_events
      WHERE entity_type = 'inventory_batch' AND entity_id = ?
      ORDER BY sequence DESC LIMIT 1
      ''',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(statusSyncEvent.read<String>('operation'), 'status');
    expect(statusSyncEvent.read<String>('payload_json'), contains('blocked'));
    await expectLater(
      store.inventory.setExpiryBatchStatus(batchId, 'expired'),
      throwsA(isA<Exception>()),
    );
    final afterInvalid = await db.customSelect(
      'SELECT status FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(afterInvalid.read<String>('status'), 'blocked');
    await store.inventory.setExpiryBatchStatus(batchId, 'active');

    await store.inventory.adjustExpiryBatchStock(
      productId: 'w11-batch-product',
      warehouseId: warehouse.id,
      batchId: batchId,
      quantityDelta: -2,
      reason: 'two units disposed from batch',
      adjustmentCategory: 'expired',
    );
    final original = (await store.inventory.stockMovements)
        .singleWhere((movement) =>
            movement.batchId == batchId && movement.quantity == -2);
    expect(await store.inventory.totalStockFromSqlite('w11-batch-product'), 3);
    await store.inventory.reverseExpiryBatchAdjustment(original.id);
    expect(await store.inventory.totalStockFromSqlite('w11-batch-product'), 5);
    await expectLater(
      store.inventory.reverseExpiryBatchAdjustment(original.id),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite('w11-batch-product'), 5);
    expect(
      await _count(
        'stock_movements',
        'reversal_of_movement_id = ? AND deleted_at = ?',
        <Variable<Object>>[
          Variable<String>(original.id),
          const Variable<String>(''),
        ],
      ),
      1,
    );
  });

  test('AUD-T01C-W11-INV001-CREATE-RACE: duplicate warehouse creation is atomic',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final before = store.inventory.warehouses
        .where((warehouse) => warehouse.name == 'W11 concurrent unique')
        .length;
    expect(before, 0);
    final attempts = <Future<void>>[
      store.inventory
          .createWarehouse(name: 'W11 concurrent unique', code: 'W11-CU'),
      store.inventory
          .createWarehouse(name: 'W11 concurrent unique', code: 'W11-CU'),
    ];
    await expectLater(Future.wait(attempts), throwsArgumentError);

    final created = store.inventory.warehouses
        .where((warehouse) => warehouse.name == 'W11 concurrent unique')
        .toList();
    expect(created, hasLength(1));
    expect(created.single.id, isNotEmpty);
    expect(created.single.code, 'W11-CU');
    final syncEvent = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT operation FROM sync_events
      WHERE entity_type = 'warehouse' AND entity_id = ?
      ORDER BY sequence DESC LIMIT 1
      ''',
      variables: <Variable<Object>>[Variable<String>(created.single.id)],
    ).getSingle();
    expect(syncEvent.read<String>('operation'), 'create');
  });

  test('AUD-T01C-W11-INV002-SALE-WAREHOUSE: configured warehouse drives sale stock',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-sale-warehouse-product',
        code: 'W11-SALE-WH',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 configured sales warehouse',
      code: 'W11-SALE',
    );
    await store.inventory.adjustStock(
      productId: 'w11-sale-warehouse-product',
      warehouseId: warehouse.id,
      quantityDelta: 4,
      reason: 'sales-warehouse fixture',
      operationReferenceId: 'AUD-T01C-W11-INV002-OPEN',
    );
    await store.inventory.setSaleWarehouseId(warehouse.id);
    expect(store.inventory.saleWarehouseId, warehouse.id);
    await store.inventory.setSaleWarehouseId(warehouse.id);
    expect(store.inventory.saleWarehouseId, warehouse.id);

    final sale = await store.commerce.createSale(
      customerName: 'W11 sale warehouse customer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <SaleItem>[
        SaleItem(
          productId: 'w11-sale-warehouse-product',
          productName: 'W11 sale warehouse product',
          quantity: 1,
          unitPrice: 10,
        ),
      ],
    );
    expect(sale.warehouseId, warehouse.id);
    expect(
      await store.inventory.totalStockFromSqlite('w11-sale-warehouse-product'),
      3,
    );
    final saleMovement = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT warehouse_id, quantity
      FROM stock_movements
      WHERE reference_id = ? AND movement_type = 'sale' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    expect(saleMovement.read<String>('warehouse_id'), warehouse.id);
    expect(saleMovement.read<double>('quantity'), -1);
  });

  test('AUD-T01C-W11-INV002-PERMISSION: sale warehouse setting requires settings access',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-settings-viewer',
        fullName: 'W11 Settings Viewer',
        username: 'w11-settings-viewer',
        passwordHash: '',
        roleId: 'w11-settings-viewer-role',
      ),
      currentRole: 'w11-settings-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    final before = store.inventory.saleWarehouseId;
    await expectLater(
      store.inventory.setSaleWarehouseId('unauthorized-warehouse'),
      throwsStateError,
    );
    expect(store.inventory.saleWarehouseId, before);
  });

  test('AUD-T01C-W11-INV003-COSTING: concurrent costing transitions retain one head',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await Future.wait(<Future<void>>[
      store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'concurrent W11 first transition',
      ),
      store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'concurrent W11 repeated transition',
      ),
    ]);
    expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.fifo);
    expect(
      store.catalog.costingMethodHistory
          .where((entry) => entry.effectiveTo == null),
      hasLength(1),
    );
    expect(
      store.catalog.costingMethodHistory
          .singleWhere((entry) => entry.effectiveTo == null)
          .method,
      InventoryCostingMethod.fifo,
    );
  });

  test('AUD-T01C-W11-INV003-PERMISSION: costing transition rejects unprivileged user',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final methodBefore = store.inventory.inventoryCostingMethod;
    final historyBefore = store.catalog.costingMethodHistory.length;
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-cost-viewer',
        fullName: 'W11 Cost Viewer',
        username: 'w11-cost-viewer',
        passwordHash: '',
        roleId: 'w11-cost-viewer-role',
      ),
      currentRole: 'w11-cost-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'must be denied',
      ),
      throwsStateError,
    );
    expect(store.inventory.inventoryCostingMethod, methodBefore);
    expect(store.catalog.costingMethodHistory.length, historyBefore);
  });

  test('AUD-T01C-W11-INV005-EDIT: permission and version race protect adjustment',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'w11-edit-product';
    const operationId = 'AUD-T01C-W11-INV005-EDIT';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'W11-EDIT',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 edit warehouse',
      code: 'W11-EDIT',
    );
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'initial count fixture',
      operationReferenceId: operationId,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-adjust-viewer',
        fullName: 'W11 Adjustment Viewer',
        username: 'w11-adjust-viewer',
        passwordHash: '',
        roleId: 'w11-adjust-viewer-role',
      ),
      currentRole: 'w11-adjust-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.editStockAdjustment(
        operationReferenceId: operationId,
        expectedVersion: 1,
        quantityDelta: 2,
        reason: 'unprivileged edit',
      ),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite(productId), 5);
    expect(await store.inventory.manualStockAdjustmentVersion(operationId), 1);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-adjust-manager',
        fullName: 'W11 Adjustment Manager',
        username: 'w11-adjust-manager',
        passwordHash: '',
        roleId: 'w11-adjust-manager-role',
      ),
      currentRole: 'w11-adjust-manager-role',
      permissions: const <String>{AppPermission.inventoryCorrectionsManage},
      rememberLogin: false,
    );
    Future<bool> edit(double replacementQuantity) async {
      try {
        await store.inventory.editStockAdjustment(
          operationReferenceId: operationId,
          expectedVersion: 1,
          quantityDelta: replacementQuantity,
          reason: 'competing corrected count',
        );
        return true;
      } on StateError {
        return false;
      }
    }

    final winners = await Future.wait(<Future<bool>>[edit(2), edit(3)]);
    expect(winners.where((won) => won), hasLength(1));
    final stockAfterWinner = await store.inventory.totalStockFromSqlite(productId);
    expect(<double>{2, 3}, contains(stockAfterWinner));
    expect(await store.inventory.manualStockAdjustmentVersion(operationId), 2);
    await expectLater(
      store.inventory.editStockAdjustment(
        operationReferenceId: operationId,
        expectedVersion: 1,
        quantityDelta: 8,
        reason: 'replay with stale version',
      ),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite(productId), stockAfterWinner);
    expect(await store.inventory.manualStockAdjustmentVersion(operationId), 2);
    expect(
      await _count(
        'stock_movements',
        'movement_group_id = ? AND deleted_at = ?',
        <Variable<Object>>[
          const Variable<String>(operationId),
          const Variable<String>(''),
        ],
      ),
      3,
    );
    final syncedMovementCount = await SqliteMigrationManager.database!
        .customSelect(
      '''
      SELECT COUNT(DISTINCT e.entity_id) AS n
      FROM sync_events e
      JOIN stock_movements m ON m.id = e.entity_id
      WHERE e.entity_type = 'stock_movement'
        AND m.movement_group_id = ? AND m.deleted_at = ''
      ''',
      variables: const <Variable<Object>>[Variable<String>(operationId)],
    ).getSingle();
    expect((syncedMovementCount.data['n'] as num).toInt(), 3);
  });

  test('AUD-T01C-W11-AUX015-COST-REPAIR: repair restores purchase-backed cost',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-cost-repair-product',
        code: 'W11-COST',
        stock: 0,
        cost: 4,
      ),
    );
    await store.commerce.createPurchase(
      supplierId: 'w11-cost-supplier',
      supplierName: 'W11 cost supplier',
      receiveNow: true,
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'w11-cost-repair-product',
          productName: 'W11 cost product',
          quantity: 5,
          unitCost: 4,
        ),
      ],
    );
    final db = SqliteMigrationManager.database!;
    final batch = await db.customSelect(
      '''
      SELECT id, unit_cost FROM inventory_batches
      WHERE product_id = ? AND source_type = 'purchase'
        AND deleted_at = ''
      LIMIT 1
      ''',
      variables: const <Variable<Object>>[
        Variable<String>('w11-cost-repair-product'),
      ],
    ).getSingle();
    final batchId = batch.read<String>('id');
    expect(batch.read<double>('unit_cost'), 4);

    await db.customStatement(
      'UPDATE inventory_batches SET unit_cost = 9 WHERE id = ?',
      <Object?>[batchId],
    );
    final repaired = await ProductCostRepairService(store).repair();
    expect(repaired.repairedBatches, 1);
    expect(repaired.unresolvedBatches, 0);
    expect(repaired.postedRevaluations, 1);
    expect(repaired.inventoryValuation, 20);
    expect(repaired.inventoryDifference.abs(), lessThanOrEqualTo(0.05));
    final repairedBatch = await db.customSelect(
      'SELECT unit_cost FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(repairedBatch.read<double>('unit_cost'), 4);
    final repairedCost = await db.customSelect(
      "SELECT average_cost FROM product_costs WHERE product_id = ? AND deleted_at = ''",
      variables: const <Variable<Object>>[
        Variable<String>('w11-cost-repair-product'),
      ],
    ).getSingle();
    expect(repairedCost.read<double>('average_cost'), 4);

    final second = await ProductCostRepairService(store).repair();
    expect(second.repairedBatches, 0);
    expect(second.postedRevaluations, 0);
  });
}
