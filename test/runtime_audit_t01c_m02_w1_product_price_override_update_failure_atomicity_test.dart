import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Evidence status: NOT_RUN. This test characterizes the existing-override
// cache/SQLite split after an injected durable write failure.
void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-PRD-016-FA-02 failed existing override update preserves old SQLite row while cache advances',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-price-override-update-failure',
        code: 'AUD-PRICE-OVERRIDE-UPDATE-FAILURE',
        stock: 0,
        price: 12,
        cost: 7,
      ));
      final price = store.catalog.productPriceFor(
        'audit-price-override-update-failure',
        'retail',
      )!;
      final database = SqliteMigrationManager.database!;

      await store.catalog.setProductPriceOverride(
        productPriceId: price.id,
        currencyCode: 'lbp',
        amount: 900000,
      );
      final beforeRows = await BusinessSqliteStore.readProductPriceOverrides(
        database,
      );
      final before = beforeRows.singleWhere(
        (row) =>
            row.productPriceId == price.id && row.currencyCode == 'LBP',
      );
      expect(before.amount, 900000);
      expect(before.isActive, isTrue);

      final trigger =
          'audit_m02_w1_reject_existing_price_override_${price.id.hashCode.abs()}';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON product_price_overrides
        WHEN NEW.id = '${before.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected existing product price override update failure');
        END;
      ''');

      try {
        await expectLater(
          store.catalog.setProductPriceOverride(
            productPriceId: price.id,
            currencyCode: 'lbp',
            amount: 1800000,
          ),
          throwsA(anything),
        );

        final cached = store.catalog.productPriceOverrideFor(price, 'LBP');
        final afterRows = await BusinessSqliteStore.readProductPriceOverrides(
          database,
        );
        final durable = afterRows.singleWhere(
          (row) =>
              row.productPriceId == price.id && row.currencyCode == 'LBP',
        );
        final rawDurableRows = await database.customSelect(
          '''SELECT id, amount, is_active, deleted_at
             FROM product_price_overrides
             WHERE product_price_id = ? AND currency_code = 'LBP' ''',
          variables: <Variable<Object>>[Variable<String>(price.id)],
        ).get();

        expect(cached?.id, before.id);
        expect(cached?.amount, 1800000);
        expect(cached?.isActive, isTrue);
        expect(durable.id, before.id);
        expect(durable.amount, 900000);
        expect(durable.isActive, isTrue);
        expect(rawDurableRows, hasLength(1));
        expect(rawDurableRows.single.read<String>('id'), before.id);
        expect(rawDurableRows.single.read<double>('amount'), 900000);
        expect(rawDurableRows.single.read<int>('is_active'), 1);
        expect(rawDurableRows.single.read<String>('deleted_at'), '');
        expect(
          afterRows.where((row) => row.productPriceId == price.id),
          hasLength(1),
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
