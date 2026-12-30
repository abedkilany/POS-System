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
    'R18-A03 AUX-004 persistence failure rolls back typed cleanup and memory',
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
        CREATE TRIGGER r18_a03_abort_sync_sequence
        BEFORE INSERT ON migration_meta
        WHEN NEW.key = 'sync_sequence_v1'
        BEGIN
          SELECT RAISE(ABORT, 'R18-A03 injected sync-sequence failure');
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
        contains('R18-A03 injected sync-sequence failure'),
      );

      // A late sync-sequence write failure must leave the loaded catalogue
      // and typed product row at their preimage; the enclosing SQLite
      // transaction rolls back the typed delete and in-memory compensation
      // restores the list before the exception escapes.
      expect(
        store.catalog.products.any((product) => product.id == _productId),
        isTrue,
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
