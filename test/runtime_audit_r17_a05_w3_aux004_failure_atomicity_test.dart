import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'r17-a05-w3-aux004-failure-product';

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'R17-A05-W3-01 AUX-004 cleanup failure restores preimage and permits retry',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        Product(
          id: _productId,
          code: 'R17-A05-W3-FAILURE',
          name: 'R17 cleanup failure fixture',
          price: 4,
          cost: 2,
          stock: 0,
          category: 'Audit',
        ),
      );
      await store.catalog.deleteProduct(_productId);
      await store.sync.markAllChangesSynced();

      final db = SqliteMigrationManager.database!;
      final durablePreimageRows = await db.customSelect(
        'SELECT id, deleted_at FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(_productId)],
      ).get();
      expect(durablePreimageRows, hasLength(1));
      final durablePreimage = durablePreimageRows.single.data;
      final tombstonePreimage = durablePreimage['deleted_at'];
      expect(tombstonePreimage, isA<String>());
      expect(tombstonePreimage as String, isNotEmpty);
      final eventPreimage = (await db.customSelect(
        "SELECT * FROM sync_events WHERE entity_type = 'product' "
        'AND entity_id = ? ORDER BY sequence, created_at, id',
        variables: <Variable<Object>>[Variable<String>(_productId)],
      ).get()).map((row) => row.data).toList();
      final queuePreimage = (await db.customSelect(
        "SELECT q.* FROM sync_queue q JOIN sync_events e ON e.id = q.change_id "
        "WHERE e.entity_type = 'product' AND e.entity_id = ? ORDER BY q.id",
        variables: <Variable<Object>>[Variable<String>(_productId)],
      ).get()).map((row) => row.data).toList();
      final legacyMirrorPreimage = (await db.customSelect(
        "SELECT key, value FROM local_key_values WHERE key = 'products_v4'",
      ).get()).map((row) => row.data).toList();

      await db.customStatement('''
        CREATE TRIGGER r17_a05_w3_abort_cleanup_delete
        AFTER DELETE ON products
        WHEN OLD.id = '$_productId'
        BEGIN
          SELECT RAISE(ABORT, 'R17-A05-W3 injected typed-delete failure');
        END
      ''');

      Object? cleanupError;
      try {
        await store.sync.cleanupSoftDeletedRecords(retention: Duration.zero);
      } catch (error) {
        cleanupError = error;
      }
      expect(cleanupError, isNotNull);
      expect(
        cleanupError.toString(),
        contains('R17-A05-W3 injected typed-delete failure'),
      );

      expect(
        store.catalog.products.any((product) => product.id == _productId),
        isTrue,
      );
      final persisted = await db.customSelect(
        'SELECT id, deleted_at FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(_productId)],
      ).get();
      expect(persisted, hasLength(1));
      expect(persisted.single.data, equals(durablePreimage));
      expect(
        persisted.single.read<String>('deleted_at'),
        equals(tombstonePreimage),
      );
      expect(
        (await db.customSelect(
          "SELECT * FROM sync_events WHERE entity_type = 'product' "
          'AND entity_id = ? ORDER BY sequence, created_at, id',
          variables: <Variable<Object>>[Variable<String>(_productId)],
        ).get()).map((row) => row.data).toList(),
        equals(eventPreimage),
      );
      expect(
        (await db.customSelect(
          "SELECT q.* FROM sync_queue q JOIN sync_events e ON e.id = q.change_id "
          "WHERE e.entity_type = 'product' AND e.entity_id = ? ORDER BY q.id",
          variables: <Variable<Object>>[Variable<String>(_productId)],
        ).get()).map((row) => row.data).toList(),
        equals(queuePreimage),
      );
      expect(
        (await db.customSelect(
          "SELECT key, value FROM local_key_values WHERE key = 'products_v4'",
        ).get()).map((row) => row.data).toList(),
        equals(legacyMirrorPreimage),
      );

      await db.customStatement(
        'DROP TRIGGER r17_a05_w3_abort_cleanup_delete',
      );
      expect(
        await store.sync.cleanupSoftDeletedRecords(retention: Duration.zero),
        1,
      );
      expect(
        store.catalog.products.any((product) => product.id == _productId),
        isFalse,
      );
      expect(
        await db.customSelect(
          'SELECT id FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(_productId)],
        ).get(),
        isEmpty,
      );
    },
  );
}
