import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-INV-009-RI-01 replayed batch adjustment creates a second movement',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'w2-expiry-replay-product',
          code: 'W2-EXP-REPLAY',
          stock: 0,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'W2 Expiry Replay Warehouse',
        code: 'W2-EXR',
      );
      await store.inventory.adjustStock(
        productId: 'w2-expiry-replay-product',
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'replay fixture opening stock',
        operationReferenceId: 'AUD-T01C-M02-W2-INV009-OPEN',
      );
      final batchRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM inventory_batches "
        "WHERE source_id = 'AUD-T01C-M02-W2-INV009-OPEN' AND deleted_at = ''",
      ).getSingle();
      final batchId = batchRow.read<String>('id');

      await store.inventory.adjustExpiryBatchStock(
        productId: 'w2-expiry-replay-product',
        warehouseId: warehouse.id,
        batchId: batchId,
        quantityDelta: -1,
        reason: 'same expired unit disposal request',
        adjustmentCategory: 'expired',
      );
      await store.inventory.adjustExpiryBatchStock(
        productId: 'w2-expiry-replay-product',
        warehouseId: warehouse.id,
        batchId: batchId,
        quantityDelta: -1,
        reason: 'same expired unit disposal request',
        adjustmentCategory: 'expired',
      );

      expect(
        await store.inventory.totalStockFromSqlite('w2-expiry-replay-product'),
        3,
      );
      final movements = await SqliteMigrationManager.database!.customSelect(
        "SELECT id, quantity, idempotency_key FROM stock_movements "
        "WHERE product_id = ? AND batch_id = ? "
        "AND movement_type = 'inventory_loss' AND deleted_at = '' "
        'ORDER BY created_at, id',
        variables: <Variable<Object>>[
          Variable<String>('w2-expiry-replay-product'),
          Variable<String>(batchId),
        ],
      ).get();
      expect(movements, hasLength(2));
      expect(
        movements.map((row) => (row.data['quantity'] as num).toDouble()),
        everyElement(-1),
      );
      expect(
        movements.map((row) => row.read<String>('idempotency_key')).toSet(),
        hasLength(2),
      );
      final eventRows = await SqliteMigrationManager.database!.customSelect(
        "SELECT entity_id, operation FROM sync_events "
        "WHERE entity_type = 'stock_movement' AND entity_id IN (?, ?) "
        'ORDER BY entity_id',
        variables: <Variable<Object>>[
          Variable<String>(movements[0].read<String>('id')),
          Variable<String>(movements[1].read<String>('id')),
        ],
      ).get();
      expect(eventRows, hasLength(2));
      expect(eventRows.map((row) => row.read<String>('operation')),
          everyElement('adjust_batch'));
    },
  );
}
