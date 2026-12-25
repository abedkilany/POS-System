import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-008-RI-01 repeating exact blocked status writes two events',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm02-w3-expiry-status-retry-product',
          code: 'M02-W3-ESR',
          stock: 0,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 expiry status retry warehouse',
        code: 'M02-W3-ESR',
      );
      await store.inventory.adjustStock(
        productId: 'm02-w3-expiry-status-retry-product',
        warehouseId: warehouse.id,
        quantityDelta: 2,
        reason: 'open expiry batch for status retry candidate',
        operationReferenceId: 'AUD-T01C-M02-W3-INV008-OPEN',
      );
      final db = SqliteMigrationManager.database!;
      final batchBefore = await db.customSelect(
        "SELECT id, version FROM inventory_batches "
        "WHERE source_id = 'AUD-T01C-M02-W3-INV008-OPEN' AND deleted_at = ''",
      ).getSingle();
      final batchId = batchBefore.read<String>('id');
      final eventCountBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'inventory_batch' AND entity_id = ? "
        "AND operation = 'status'",
        variables: <Variable<Object>>[Variable<String>(batchId)],
      ).getSingle();

      await store.inventory.setExpiryBatchStatus(batchId, 'blocked');
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await store.inventory.setExpiryBatchStatus(batchId, 'blocked');

      final batchAfter = await db.customSelect(
        'SELECT status, version FROM inventory_batches WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(batchId)],
      ).getSingle();
      expect(batchAfter.read<String>('status'), 'blocked');
      expect(batchAfter.read<int>('version'), batchBefore.read<int>('version') + 2);
      final events = await db.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'inventory_batch' AND entity_id = ? "
        "AND operation = 'status' ORDER BY created_at, id",
        variables: <Variable<Object>>[Variable<String>(batchId)],
      ).get();
      expect(events.length, eventCountBefore.read<int>('n') + 2);
      for (final row in events) {
        final payload =
            jsonDecode(row.read<String>('payload_json')) as Map<String, dynamic>;
        expect(payload['id'], batchId);
        expect(payload['status'], 'blocked');
      }
    },
  );
}
