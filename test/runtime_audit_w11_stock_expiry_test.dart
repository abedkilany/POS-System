import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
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

    await store.inventory.setExpiryBatchStatus(batchId, 'blocked');
    final blocked = await db.customSelect(
      'SELECT status, version FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(blocked.read<String>('status'), 'blocked');
    expect(blocked.read<int>('version'), batchRow.read<int>('version') + 1);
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
}
