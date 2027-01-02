import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _seedAdjustmentProducts(AppStore store) async {
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: 'audit-adjust-product-a',
      code: 'AUD-ADJ-A',
      stock: 0,
      price: 10,
      cost: 4,
    ),
  );
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: 'audit-adjust-product-b',
      code: 'AUD-ADJ-B',
      stock: 0,
      price: 12,
      cost: 6,
    ),
  );
}

Future<void> _adjust(
  AppStore store, {
  required String productId,
  required String warehouseId,
  required double quantityDelta,
  required String operationId,
}) =>
    store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouseId,
      quantityDelta: quantityDelta,
      reason: 'audit adjustment',
      adjustmentCategory: 'opening',
      notes: 'same operation payload',
      evidenceRef: 'audit-fixture',
      operationReferenceId: operationId,
    );

Future<int> _countRows(
  String table, {
  String where = '1 = 1',
  List<Variable<Object>> variables = const <Variable<Object>>[],
}) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: variables,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<double> _batchQuantity(String operationId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT COALESCE(SUM(balance.quantity), 0) AS quantity
    FROM inventory_batch_balances balance
    INNER JOIN inventory_batches batch ON batch.id = balance.batch_id
    WHERE batch.id LIKE ?
    ''',
    variables: <Variable<Object>>[
      Variable<String>('$operationId-batch-%'),
    ],
  ).getSingle();
  return (row.data['quantity'] as num? ?? 0).toDouble();
}

Future<double> _warehouseQuantity(
  AppStore store, {
  required String warehouseId,
  required String productId,
}) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT COALESCE(SUM(quantity), 0) AS quantity
    FROM warehouse_inventory
    WHERE store_id = ? AND warehouse_id = ? AND product_id = ?
    ''',
    variables: <Variable<Object>>[
      Variable<String>(store.runtime.identity.storeId),
      Variable<String>(warehouseId),
      Variable<String>(productId),
    ],
  ).getSingle();
  return (row.data['quantity'] as num? ?? 0).toDouble();
}

Future<void> _expectOneAdjustment(
  AppStore store, {
  required String operationId,
  required String warehouseId,
  required double productAQuantity,
  required double productBQuantity,
  required double batchQuantity,
}) async {
  expect(
    await _warehouseQuantity(
      store,
      warehouseId: warehouseId,
      productId: 'audit-adjust-product-a',
    ),
    productAQuantity,
  );
  expect(
    await _warehouseQuantity(
      store,
      warehouseId: warehouseId,
      productId: 'audit-adjust-product-b',
    ),
    productBQuantity,
  );
  expect(
    await _countRows(
      'stock_movements',
      where: 'movement_group_id = ? AND deleted_at = ?',
      variables: <Variable<Object>>[
        Variable<String>(operationId),
        const Variable<String>(''),
      ],
    ),
    1,
  );
  expect(await _batchQuantity(operationId), batchQuantity);
  expect(
    await _countRows(
      'journal_entries',
      where: 'reference_id = ? AND status = ? AND deleted_at = ?',
      variables: <Variable<Object>>[
        Variable<String>(operationId),
        const Variable<String>('posted'),
        const Variable<String>(''),
      ],
    ),
    1,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'manual adjustment replay with the same payload changes stock only once',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _seedAdjustmentProducts(store);
      final warehouse = await store.inventory.createWarehouse(
        name: 'Adjustment Replay Warehouse',
        code: 'ADJR',
      );
      const operationId = 'audit-adjust-replay-same-payload';

      await _adjust(
        store,
        productId: 'audit-adjust-product-a',
        warehouseId: warehouse.id,
        quantityDelta: 5,
        operationId: operationId,
      );
      await _adjust(
        store,
        productId: 'audit-adjust-product-a',
        warehouseId: warehouse.id,
        quantityDelta: 5,
        operationId: operationId,
      );

      await _expectOneAdjustment(
        store,
        operationId: operationId,
        warehouseId: warehouse.id,
        productAQuantity: 5,
        productBQuantity: 0,
        batchQuantity: 5,
      );
    },
  );

  test(
    'manual adjustment rejects a reused group identity with changed payload',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _seedAdjustmentProducts(store);
      final warehouse = await store.inventory.createWarehouse(
        name: 'Adjustment Conflict Warehouse',
        code: 'ADJC',
      );
      const operationId = 'audit-adjust-replay-changed-payload';

      await _adjust(
        store,
        productId: 'audit-adjust-product-a',
        warehouseId: warehouse.id,
        quantityDelta: 5,
        operationId: operationId,
      );

      Object? replayError;
      try {
        await _adjust(
          store,
          productId: 'audit-adjust-product-b',
          warehouseId: warehouse.id,
          quantityDelta: 7,
          operationId: operationId,
        );
      } catch (error) {
        replayError = error;
      }

      await _expectOneAdjustment(
        store,
        operationId: operationId,
        warehouseId: warehouse.id,
        productAQuantity: 5,
        productBQuantity: 0,
        batchQuantity: 5,
      );
      expect(
        replayError,
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Inventory adjustment reference was reused with different request data.',
        ),
        reason:
            'Reusing an adjustment identity with a different product and quantity must be rejected.',
      );
    },
  );

  test(
    'concurrent manual adjustment replay commits one stock and accounting effect',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _seedAdjustmentProducts(store);
      final warehouse = await store.inventory.createWarehouse(
        name: 'Adjustment Concurrency Warehouse',
        code: 'ADJQ',
      );
      const operationId = 'audit-adjust-replay-concurrent';

      Future<Object?> submit() async {
        try {
          await _adjust(
            store,
            productId: 'audit-adjust-product-a',
            warehouseId: warehouse.id,
            quantityDelta: 5,
            operationId: operationId,
          );
          return null;
        } catch (error) {
          return error;
        }
      }

      final outcomes = await Future.wait<Object?>(<Future<Object?>>[
        submit(),
        submit(),
      ]);
      expect(outcomes.any((outcome) => outcome == null), isTrue);

      await _expectOneAdjustment(
        store,
        operationId: operationId,
        warehouseId: warehouse.id,
        productAQuantity: 5,
        productBQuantity: 0,
        batchQuantity: 5,
      );
    },
  );
}
