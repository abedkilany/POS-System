import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-PRD-016-FA-01 failed override row write leaves cache ahead of durable state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-price-override-failure',
        code: 'AUD-PRICE-OVERRIDE-FAILURE',
        stock: 0,
        price: 12,
        cost: 7,
      ));
      final price = store.catalog.productPriceFor(
        'audit-price-override-failure',
        'retail',
      )!;
      final database = SqliteMigrationManager.database!;
      final durableBefore =
          await BusinessSqliteStore.readProductPriceOverrides(database);
      expect(
        durableBefore.any((row) => row.productPriceId == price.id),
        isFalse,
      );

      const trigger = 'audit_m02_w1_reject_price_override_insert';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON product_price_overrides
        WHEN NEW.product_price_id = '${price.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected product price override persistence failure');
        END;
      ''');

      try {
        await expectLater(
          store.catalog.setProductPriceOverride(
            productPriceId: price.id,
            currencyCode: 'lbp',
            amount: 900000,
          ),
          throwsA(anything),
        );

        final cachedAfter =
            store.catalog.productPriceOverrideFor(price, 'LBP');
        final durableAfter =
            await BusinessSqliteStore.readProductPriceOverrides(database);
        expect(cachedAfter?.amount, 900000);
        expect(cachedAfter?.isActive, isTrue);
        expect(
          durableAfter.any((row) => row.productPriceId == price.id),
          isFalse,
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );

  test(
    'AUD-T01C-M02-W1-PRD-016-N-02 successful override create and deactivate reach SQLite',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-price-override-durable',
        code: 'AUD-PRICE-OVERRIDE-DURABLE',
        stock: 0,
        price: 12,
        cost: 7,
      ));
      final price = store.catalog.productPriceFor(
        'audit-price-override-durable',
        'retail',
      )!;
      final database = SqliteMigrationManager.database!;

      await store.catalog.setProductPriceOverride(
        productPriceId: price.id,
        currencyCode: 'lbp',
        amount: 900000,
      );
      var durableRows =
          await BusinessSqliteStore.readProductPriceOverrides(database);
      var durableOverride = durableRows.singleWhere(
        (row) =>
            row.productPriceId == price.id && row.currencyCode == 'LBP',
      );
      expect(durableOverride.amount, 900000);
      expect(durableOverride.isActive, isTrue);
      expect(
        store.catalog.productPriceOverrideFor(price, 'LBP')?.id,
        durableOverride.id,
      );

      await store.catalog.removeProductPriceOverride(price.id, 'lbp');
      durableRows =
          await BusinessSqliteStore.readProductPriceOverrides(database);
      durableOverride = durableRows.singleWhere(
        (row) =>
            row.productPriceId == price.id && row.currencyCode == 'LBP',
      );
      expect(durableOverride.id, store.catalog.productPriceOverrideFor(
        price,
        'LBP',
      )?.id);
      expect(durableOverride.amount, 900000);
      expect(durableOverride.isActive, isFalse);
    },
  );
}
