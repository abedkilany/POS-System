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
    'R17-A05-W3-01 AUX-004 cleanup persistence failure splits memory and SQLite',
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
        'SELECT id, deleted_at FROM products_v4 WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(_productId)],
      ).get();
      expect(durablePreimageRows, hasLength(1));
      final durablePreimage = durablePreimageRows.single.data;
      final tombstonePreimage = durablePreimage['deleted_at'];
      expect(tombstonePreimage, isA<String>());
      expect(tombstonePreimage as String, isNotEmpty);

      await db.customStatement('''
        CREATE TRIGGER r17_a05_w3_abort_sync_sequence
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = 'sync_sequence_v1'
        BEGIN
          SELECT RAISE(ABORT, 'R17-A05-W3 injected sync-sequence failure');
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
        contains('R17-A05-W3 injected sync-sequence failure'),
      );

      // The current cleanup mutates the live catalogue before persisting its
      // final sync state. The injected late persistence failure therefore
      // exposes a split: runtime has removed the tombstone while SQLite still
      // contains the durable product row.
      expect(
        store.catalog.products.any((product) => product.id == _productId),
        isFalse,
      );
      final persisted = await db.customSelect(
        'SELECT id, deleted_at FROM products_v4 WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(_productId)],
      ).get();
      expect(persisted, hasLength(1));
      expect(persisted.single.data, equals(durablePreimage));
      expect(
        persisted.single.read<String>('deleted_at'),
        equals(tombstonePreimage),
      );
    },
  );
}
