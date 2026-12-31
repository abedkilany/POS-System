import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-PRD-012-RI-01 replaying product delete by stable ID keeps one tombstone and event',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-product-delete-replay';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W3-DELETE-REPLAY',
          name: 'M02 W3 Delete Replay',
          stock: 0,
        ),
      );
      final db = SqliteMigrationManager.database!;
      final eventsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'product' AND entity_id = ? AND operation = 'delete'",
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();

      await store.catalog.deleteProduct(productId);
      final firstDelete = await db.customSelect(
        'SELECT id, deleted_at, version FROM products WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(firstDelete.read<String>('deleted_at'), isNotEmpty);
      await store.catalog.deleteProduct(productId);

      final tombstones = await db.customSelect(
        'SELECT id, deleted_at, version FROM products WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).get();
      expect(tombstones, hasLength(1));
      expect(tombstones.single.read<String>('deleted_at'),
          firstDelete.read<String>('deleted_at'));
      expect(tombstones.single.read<int>('version'), firstDelete.read<int>('version'));
      final eventCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'product' AND entity_id = ? AND operation = 'delete'",
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(
        eventCount.read<int>('n'),
        eventsBefore.read<int>('n') + 1,
      );
      final deleteEvent = await db.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'product' AND entity_id = ? AND operation = 'delete'",
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(deleteEvent.read<String>('payload_json'), contains(productId));
      expect(store.catalog.productById(productId), isNull);
    },
  );
}
