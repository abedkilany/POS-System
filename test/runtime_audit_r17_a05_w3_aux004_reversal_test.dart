import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'r17-a05-w3-aux004-reload-product';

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
    'R17-A05-W3-04 AUX-004 reload recovers the persisted tombstone and history',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: _productId,
          code: 'R17-A05-W3-RELOAD',
          name: 'R17 cleanup in-process reload fixture',
          stock: 0,
          cost: 2,
        ),
      );
      await store.catalog.deleteProduct(_productId);
      await store.sync.markAllChangesSynced();

      const productVariables = <Variable<Object>>[Variable<String>(_productId)];
      final durablePreimage = await _rows(
        'SELECT id, deleted_at FROM products WHERE id = ?',
        productVariables,
      );
      expect(durablePreimage, hasLength(1));
      final exactTombstone = durablePreimage.single['deleted_at'];
      expect(exactTombstone, isNotEmpty);
      final historyPreimage = await _rows(
        "SELECT * FROM sync_events WHERE entity_type = 'product' "
        'AND entity_id = ? ORDER BY sequence, created_at, id',
        productVariables,
      );
      expect(historyPreimage, isNotEmpty);
      expect(
        historyPreimage.any((row) => row['operation'] == 'delete'),
        isTrue,
      );

      final removed = await store.sync.cleanupSoftDeletedRecords(
        retention: Duration.zero,
      );
      expect(removed, 1);
      expect(
        store.catalog.products.any((product) => product.id == _productId),
        isFalse,
      );
      expect(
        await _rows(
          'SELECT id, deleted_at FROM products WHERE id = ?',
          productVariables,
        ),
        equals(durablePreimage),
      );

      // This is the supported in-process typed-data refresh path. It reloads
      // the still-durable tombstone; it does not compensate by undeleting or
      // deleting the physical row and does not synthesize replacement history.
      await store.runtime.refreshAfterDatabaseChange('products_v4');
      final recovered = store.catalog.products.singleWhere(
        (product) => product.id == _productId,
      );
      expect(recovered.isDeleted, isTrue);
      expect(recovered.deletedAt?.toIso8601String(), exactTombstone);
      expect(
        await _rows(
          'SELECT id, deleted_at FROM products WHERE id = ?',
          productVariables,
        ),
        equals(durablePreimage),
      );
      expect(
        await _rows(
          "SELECT * FROM sync_events WHERE entity_type = 'product' "
          'AND entity_id = ? ORDER BY sequence, created_at, id',
          productVariables,
        ),
        equals(historyPreimage),
      );
    },
  );
}
