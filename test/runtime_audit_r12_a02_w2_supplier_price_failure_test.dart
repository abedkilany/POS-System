import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _eventCount(String id) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT COUNT(*) AS n FROM sync_events "
    "WHERE entity_type = 'supplier_product_price' AND entity_id = ?",
    variables: <Variable<Object>>[Variable<String>(id)],
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R12-A02-W2-PRD020-FA-01 injected supplier price update failure exposes partial cache and event write',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final db = SqliteMigrationManager.database!;
      const priceId = 'r12-supplier-price-failure';
      const productId = 'r12-supplier-price-product';
      final price = SupplierProductPrice(
        id: priceId,
        productId: productId,
        supplierId: 'r12-supplier',
        cost: 3,
        currency: 'USD',
      );
      await store.commerce.addOrUpdateSupplierProductPrice(price);
      final eventsBefore = await _eventCount(priceId);
      await db.customStatement('''
        CREATE TEMP TRIGGER r12_supplier_price_update_failure
        BEFORE INSERT ON supplier_product_prices
        WHEN NEW.id = '$priceId'
        BEGIN SELECT RAISE(ABORT, 'R12 injected supplier price write failure'); END
        ''');

      try {
        await expectLater(
          store.commerce.addOrUpdateSupplierProductPrice(price.copyWith(cost: 4)),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('R12 injected supplier price write failure'))),
        );

        final cached = store.commerce.supplierProductPriceFor(
          productId: productId,
          supplierId: 'r12-supplier',
        )!;
        final durableRows = await db.customSelect(
          'SELECT id, cost, currency FROM supplier_product_prices WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(priceId)],
        ).get();
        expect(cached.id, priceId);
        expect(cached.cost, 4);
        expect(cached.priceHistory, hasLength(1));
        expect(cached.priceHistory.single.oldCost, 3);
        expect(cached.priceHistory.single.newCost, 4);
        expect(durableRows, hasLength(1));
        expect(durableRows.single.read<String>('id'), priceId);
        expect(durableRows.single.read<double>('cost'), 3);
        expect(durableRows.single.read<String>('currency'), 'USD');
        expect(await _eventCount(priceId), greaterThan(eventsBefore));
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS r12_supplier_price_update_failure');
      }
    },
  );
}
