import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-PRD-017-FA-01 failed override removal compares cached and durable rows',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w1-prd017-remove-failure';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W1-PRD017',
          stock: 0,
          price: 12,
          cost: 7,
        ),
      );
      final price = store.catalog.productPriceFor(productId, 'retail')!;
      await store.catalog.setProductPriceOverride(
        productPriceId: price.id,
        currencyCode: 'LBP',
        amount: 900000,
      );
      final database = SqliteMigrationManager.database!;
      final before = (await BusinessSqliteStore.readProductPriceOverrides(
        database,
      )).singleWhere(
        (row) =>
            row.productPriceId == price.id && row.currencyCode == 'LBP',
      );
      expect(before.amount, 900000);
      expect(before.isActive, isTrue);
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-prd017-editor',
          fullName: 'Price override editor',
          username: 'm02-w1-prd017-editor',
          passwordHash: '',
          roleId: 'm02-w1-prd017-editor-role',
        ),
        currentRole: 'Price override editor',
        permissions: const <String>{AppPermission.productsEdit},
        rememberLogin: false,
      );

      const trigger = 'audit_m02_w1_reject_price_override_update';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE UPDATE ON product_price_overrides
        WHEN OLD.id = '${before.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected product price override removal failure');
        END;
      ''');
      try {
        await expectLater(
          store.catalog.removeProductPriceOverride(price.id, 'lbp'),
          throwsA(anything),
        );

        final cached = store.catalog.productPriceOverrideFor(price, 'LBP');
        final durableRows =
            await BusinessSqliteStore.readProductPriceOverrides(database);
        final durable = durableRows.singleWhere(
          (row) =>
              row.productPriceId == price.id && row.currencyCode == 'LBP',
        );
        expect(cached?.id, before.id);
        expect(cached?.isActive, isFalse);
        expect(cached?.amount, 900000);
        expect(durable.id, before.id);
        expect(durable.isActive, isTrue);
        expect(durable.amount, 900000);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
