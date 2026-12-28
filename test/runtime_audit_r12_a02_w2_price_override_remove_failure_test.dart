import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R12-A02-W2-PRD017-FA-01 injected removal failure exposes cache and SQLite divergence',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'r12-price-override-remove-failure',
        code: 'R12-PRICE-REMOVE-FAILURE',
        stock: 0,
      ));
      final price = store.catalog.productPriceFor(
        'r12-price-override-remove-failure',
        'retail',
      )!;
      await store.catalog.setProductPriceOverride(
        productPriceId: price.id,
        currencyCode: 'lbp',
        amount: 900000,
      );
      final db = SqliteMigrationManager.database!;
      final beforeRows = await BusinessSqliteStore.readProductPriceOverrides(db);
      final before = beforeRows.singleWhere(
        (row) => row.productPriceId == price.id && row.currencyCode == 'LBP',
      );
      final trigger = 'r12_reject_price_override_remove_${price.id.hashCode.abs()}';
      await db.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON product_price_overrides
        WHEN NEW.id = '${before.id}'
        BEGIN SELECT RAISE(ABORT, 'R12 injected price override remove failure'); END
        ''');

      try {
        await expectLater(
          store.catalog.removeProductPriceOverride(price.id, 'lbp'),
          throwsA(predicate<Object>((error) => error
              .toString()
              .contains('R12 injected price override remove failure'))),
        );

        final cached = store.catalog.productPriceOverrideFor(price, 'LBP');
        final afterRows = await BusinessSqliteStore.readProductPriceOverrides(db);
        final durable = afterRows.singleWhere(
          (row) => row.productPriceId == price.id && row.currencyCode == 'LBP',
        );
        expect(cached?.id, before.id);
        expect(cached?.isActive, isFalse);
        expect(durable.id, before.id);
        expect(durable.amount, 900000);
        expect(durable.isActive, isTrue);
        expect(
          afterRows.where((row) => row.productPriceId == price.id),
          hasLength(1),
        );
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
