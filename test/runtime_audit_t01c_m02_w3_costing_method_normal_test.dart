import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/product_costing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-003-N-01 costing method transition stores the active method and FIFO opening layer',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-costing-normal-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W3-COSTING-NORMAL',
          name: 'M02 W3 Costing Normal',
          stock: 0,
          cost: 3,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 costing warehouse',
        code: 'M02-W3-CNW',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 2,
        reason: 'Seed positive inventory for costing transition',
        operationReferenceId: 'AUD-T01C-M02-W3-INV003-SEED',
      );

      await store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'M02 W3 observable FIFO transition',
      );

      final db = SqliteMigrationManager.database!;
      final history = await db.customSelect(
        'SELECT id, method, effective_to FROM costing_method_history '
        'WHERE method = ? AND reason = ?',
        variables: const <Variable<Object>>[
          Variable<String>('fifo'),
          Variable<String>('M02 W3 observable FIFO transition'),
        ],
      ).getSingle();
      expect(history.read<String>('id'), isNotEmpty);
      expect(history.read<String>('effective_to'), '');
      expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.fifo);

      final setting = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('inventory_costing_method_v1'),
        ],
      ).getSingle();
      expect(setting.read<String>('value'), 'fifo');

      final openingLayers = await db.customSelect(
        'SELECT product_id, quantity_received, quantity_remaining, unit_cost, '
        'source_type, source_id FROM inventory_cost_layers '
        'WHERE product_id = ? AND source_type = ? AND source_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>(productId),
          const Variable<String>('costing_method_opening'),
          Variable<String>(history.read<String>('id')),
        ],
      ).get();
      expect(openingLayers, hasLength(1));
      expect(openingLayers.single.read<double>('quantity_received'), 2);
      expect(openingLayers.single.read<double>('quantity_remaining'), 2);
      expect(openingLayers.single.read<double>('unit_cost'), 3);

      final snapshotChunks = await store.sync.exportSnapshotChunks(
        kind: 'full_store',
      );
      final snapshot = store.sync.snapshotPayloadFromChunks(snapshotChunks);
      final serializedHistory = (snapshot['costingMethodHistory'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((row) => row['id'] == history.read<String>('id'));
      expect(serializedHistory['method'], 'fifo');
      expect(serializedHistory['effectiveTo'], isNull);
      expect(
        (snapshot['inventoryCostLayers'] as List)
            .cast<Map<String, dynamic>>()
            .where((row) => row['sourceId'] == history.read<String>('id')),
        hasLength(1),
      );
    },
  );
}
