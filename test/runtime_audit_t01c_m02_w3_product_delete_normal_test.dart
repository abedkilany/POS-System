import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-PRD-003-N-01 delete product records durable deletion',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-product-delete';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-PRODUCT-DELETE',
        stock: 0,
      ));

      await store.catalog.deleteProduct(productId);

      expect(store.catalog.productById(productId), isNull);
      final db = SqliteMigrationManager.database!;
      final productRow = await db.customSelect(
        'SELECT id, deleted_at FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(productRow.read<String>('id'), productId);
      expect(productRow.read<String>('deleted_at'), isNotEmpty);
      final deleteEvent = await db.customSelect(
        "SELECT entity_id, operation FROM sync_events "
        "WHERE entity_type = 'product' AND entity_id = ? "
        "AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(deleteEvent.read<String>('entity_id'), productId);
      expect(deleteEvent.read<String>('operation'), 'delete');
    },
  );
}
