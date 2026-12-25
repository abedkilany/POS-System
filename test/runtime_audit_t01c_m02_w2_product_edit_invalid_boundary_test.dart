import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-PRD-002-I-01 negative product price leaves saved product unchanged',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w2-negative-price-edit',
        code: 'M02-W2-NEG-PRICE',
        name: 'Negative price boundary product',
        stock: 0,
        price: 12,
      );
      await store.catalog.addOrUpdateProduct(product);
      final db = SqliteMigrationManager.database!;
      final eventsBefore = await db.customSelect(
        'SELECT COUNT(*) AS n FROM sync_events '
        "WHERE entity_type = 'product' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();

      await expectLater(
        store.catalog.addOrUpdateProduct(product.copyWith(price: -1)),
        throwsArgumentError,
      );

      expect(store.catalog.productById(product.id)!.price, product.price);
      final row = await db.customSelect(
        'SELECT id, name, price FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      expect(row.read<String>('id'), product.id);
      expect(row.read<String>('name'), product.name);
      expect(row.read<double>('price'), product.price);
      final eventsAfter = await db.customSelect(
        'SELECT COUNT(*) AS n FROM sync_events '
        "WHERE entity_type = 'product' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      expect(eventsAfter.read<int>('n'), eventsBefore.read<int>('n'));
    },
  );
}
