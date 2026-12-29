import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product_pricing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-PRD016-FA-01 failed existing currency override update preserves cache and SQLite preimages then retries',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-prd016-manager',
          fullName: 'R17 Price Manager',
          username: 'r17-prd016-manager',
          passwordHash: '',
          roleId: 'r17-prd016-manager-role',
          extraPermissions: <String>{AppPermission.productsEdit},
        ),
        currentRole: 'r17-prd016-manager-role',
        permissions: const <String>{AppPermission.productsEdit},
        rememberLogin: false,
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'r17-prd016-product',
          code: 'R17-PRD016',
        ),
      );
      await store.catalog.setDefaultProductBasePrice(
        productId: 'r17-prd016-product',
        unitId: 'base',
        amount: 10,
        currencyCode: 'USD',
      );
      final basePrice =
          store.catalog.defaultProductPriceFor('r17-prd016-product')!;
      await store.catalog.setProductPriceOverride(
        productPriceId: basePrice.id,
        currencyCode: 'LBP',
        amount: 900000,
      );
      final cachedBefore = store.catalog.productPriceOverrides.singleWhere(
        (item) =>
            item.productPriceId == basePrice.id && item.currencyCode == 'LBP',
      );
      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER r17_fail_price_override_update
        BEFORE INSERT ON product_price_overrides
        WHEN NEW.id = '${cachedBefore.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected R17 price override update failure');
        END
      ''');
      try {
        await expectLater(
          store.catalog.setProductPriceOverride(
            productPriceId: basePrice.id,
            currencyCode: 'LBP',
            amount: 1800000,
          ),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected R17 price override update failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS r17_fail_price_override_update',
        );
      }

      final cachedAfterFailure = store.catalog.productPriceOverrides.singleWhere(
        (item) => item.id == cachedBefore.id,
      );
      expect(cachedAfterFailure.amount, 900000);
      expect(cachedAfterFailure.isActive, isTrue);
      final durableAfterFailure = await db.customSelect(
        'SELECT id, amount, is_active FROM product_price_overrides '
        'WHERE product_price_id = ? AND currency_code = ?',
        variables: <Variable<Object>>[
          Variable<String>(basePrice.id),
          const Variable<String>('LBP'),
        ],
      ).getSingle();
      expect(durableAfterFailure.read<String>('id'), cachedBefore.id);
      expect(durableAfterFailure.read<double>('amount'), 900000);
      expect(durableAfterFailure.read<int>('is_active'), 1);

      await store.catalog.setProductPriceOverride(
        productPriceId: basePrice.id,
        currencyCode: 'LBP',
        amount: 1800000,
      );
      final cachedAfterRetry = store.catalog.productPriceOverrides.singleWhere(
        (item) => item.id == cachedBefore.id,
      );
      expect(cachedAfterRetry.amount, 1800000);
      final durableAfterRetry = await db.customSelect(
        'SELECT id, amount, is_active FROM product_price_overrides '
        'WHERE product_price_id = ? AND currency_code = ?',
        variables: <Variable<Object>>[
          Variable<String>(basePrice.id),
          const Variable<String>('LBP'),
        ],
      ).getSingle();
      expect(durableAfterRetry.read<String>('id'), cachedBefore.id);
      expect(durableAfterRetry.read<double>('amount'), 1800000);
      expect(durableAfterRetry.read<int>('is_active'), 1);
    },
  );
}
