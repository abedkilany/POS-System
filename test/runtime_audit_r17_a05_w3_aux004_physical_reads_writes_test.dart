import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _eligibleId = 'r17-a05-w3-aux004-eligible-product';
const _pendingId = 'r17-a05-w3-aux004-pending-product';

Future<List<Map<String, Object?>>> _rows(
  String sql, [
  List<Variable<Object>> variables = const <Variable<Object>>[],
]) async {
  final rows = await SqliteMigrationManager.database!
      .customSelect(sql, variables: variables)
      .get();
  return rows.map((row) => row.data).toList(growable: false);
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'R18-A03 AUX-004 cleanup deletes eligible typed row and preserves pending tombstone',
    () async {
      final store = await support.readyPhase5SqliteStore();
      Future<void> addAndDelete(String id, String code) async {
        await store.catalog.addOrUpdateProduct(
          Product(
            id: id,
            code: code,
            name: code,
            price: 4,
            cost: 2,
            stock: 0,
            category: 'Audit',
          ),
        );
        await store.catalog.deleteProduct(id);
      }

      await addAndDelete(_eligibleId, 'R17-A05-W3-ELIGIBLE');
      await store.sync.markAllChangesSynced();
      await addAndDelete(_pendingId, 'R17-A05-W3-PENDING');

      final db = SqliteMigrationManager.database!;
      const productVariables = <Variable<Object>>[
        Variable<String>(_eligibleId),
        Variable<String>(_pendingId),
      ];
      final productPreimage = await _rows(
        'SELECT id, deleted_at FROM products_v4 WHERE id IN (?, ?) ORDER BY id',
        productVariables,
      );
      expect(productPreimage, hasLength(2));
      expect(productPreimage.every((row) => row['deleted_at'] != ''), isTrue);

      final mirrorPreimage = await _rows(
        "SELECT key FROM local_key_values WHERE key = 'products_v4'",
      );
      final syncEventsPreimage = await _rows(
        "SELECT * FROM sync_events WHERE entity_type = 'product' "
        'AND entity_id IN (?, ?) ORDER BY id',
        productVariables,
      );
      final pendingChangesPreimage = await _rows(
        "SELECT * FROM pending_sync_changes WHERE entity_type = 'product' "
        'AND entity_id IN (?, ?) ORDER BY id',
        productVariables,
      );
      final syncQueuePreimage = await _rows(
        "SELECT q.* FROM sync_queue q JOIN sync_events e ON e.id = q.change_id "
        "WHERE e.entity_type = 'product' AND e.entity_id IN (?, ?) ORDER BY q.id",
        productVariables,
      );
      final sequencePreimage = await _rows(
        "SELECT key, value FROM migration_meta WHERE key = 'sync_sequence_v1'",
      );

      final removed = await store.sync.cleanupSoftDeletedRecords(
        retention: Duration.zero,
      );

      expect(removed, 1);
      expect(
        store.catalog.products.any((product) => product.id == _eligibleId),
        isFalse,
      );
      expect(
        store.catalog.products.any((product) => product.id == _pendingId),
        isTrue,
      );

      // Cleanup removes only the eligible tombstone from its typed table.
      // It does not rewrite sync history or the legacy local-key mirror, and
      // the pending tombstone remains protected from cleanup.
      expect(
        await _rows(
          'SELECT id, deleted_at FROM products_v4 WHERE id IN (?, ?) ORDER BY id',
          productVariables,
        ),
        equals(productPreimage.where((row) => row['id'] == _pendingId).toList()),
      );
      expect(
        await _rows(
          "SELECT key FROM local_key_values WHERE key = 'products_v4'",
        ),
        equals(mirrorPreimage),
      );
      expect(
        await _rows(
          "SELECT * FROM sync_events WHERE entity_type = 'product' "
          'AND entity_id IN (?, ?) ORDER BY id',
          productVariables,
        ),
        equals(syncEventsPreimage),
      );
      expect(
        await _rows(
          "SELECT * FROM pending_sync_changes WHERE entity_type = 'product' "
          'AND entity_id IN (?, ?) ORDER BY id',
          productVariables,
        ),
        equals(pendingChangesPreimage),
      );
      expect(
        await _rows(
          "SELECT q.* FROM sync_queue q JOIN sync_events e ON e.id = q.change_id "
          "WHERE e.entity_type = 'product' AND e.entity_id IN (?, ?) ORDER BY q.id",
          productVariables,
        ),
        equals(syncQueuePreimage),
      );
      expect(
        await _rows(
          "SELECT key, value FROM migration_meta WHERE key = 'sync_sequence_v1'",
        ),
        equals(sequencePreimage),
      );
    },
  );
}
