import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/snapshot/unified_snapshot.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-PRD-014-N-01 set product price persists selected list and history',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-price-list-normal';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-PRICE-NORMAL',
        stock: 0,
        price: 12,
      ));

      await store.catalog.setProductBasePriceForList(
        productId: productId,
        priceListId: 'wholesale',
        amount: 8.5,
        currencyCode: ' usd ',
      );

      final price = store.catalog.productPriceFor(productId, 'wholesale')!;
      expect(price.baseAmount, 8.5);
      expect(price.baseCurrencyCode, 'USD');
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, product_id, price_list_id, unit_id, base_currency_code, '
        'base_amount FROM product_prices WHERE product_id = ? '
        'AND price_list_id = ? AND unit_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>('wholesale'),
          Variable<String>('base'),
        ],
      ).getSingle();
      expect(row.read<String>('id'), price.id);
      expect(row.read<String>('product_id'), productId);
      expect(row.read<String>('price_list_id'), 'wholesale');
      expect(row.read<String>('unit_id'), 'base');
      expect(row.read<String>('base_currency_code'), 'USD');
      expect(row.read<double>('base_amount'), 8.5);
      final historyRow =
          await SqliteMigrationManager.database!.customSelect(
        'SELECT product_id, price_list_id, currency_code, old_amount, new_amount '
        'FROM product_price_history WHERE product_id = ? AND price_list_id = ? '
        'ORDER BY changed_at DESC LIMIT 1',
        variables: <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>('wholesale'),
        ],
      ).getSingle();
      expect(historyRow.read<String>('product_id'), productId);
      expect(historyRow.read<String>('price_list_id'), 'wholesale');
      expect(historyRow.read<String>('currency_code'), 'USD');
      expect(historyRow.read<double>('old_amount'), 0);
      expect(historyRow.read<double>('new_amount'), 8.5);
      final history = await store.catalog.productPriceHistoryForProduct(productId);
      expect(
        history.any((entry) =>
            entry.priceListId == 'wholesale' &&
            entry.oldAmount == 0 &&
            entry.newAmount == 8.5 &&
            entry.currencyCode == 'USD'),
        isTrue,
      );
      final snapshotChunks = await store.sync.exportSnapshotChunks(
        sectionIds: <String>{
          UnifiedSnapshotCatalog.productsCustomersSuppliers.id,
        },
      );
      final snapshot = store.sync.snapshotPayloadFromChunks(snapshotChunks);
      final snapshotPrices = (snapshot['productPrices'] as List<dynamic>)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .where((item) => item['id'] == price.id)
          .toList(growable: false);
      expect(snapshotPrices, hasLength(1));
      expect(snapshotPrices.single['productId'], productId);
      expect(snapshotPrices.single['priceListId'], 'wholesale');
      expect(snapshotPrices.single['unitId'], 'base');
      expect(snapshotPrices.single['baseCurrencyCode'], 'USD');
      expect(snapshotPrices.single['baseAmount'], 8.5);
    },
  );

  test(
    'AUD-T01C-M02-W3-PRD-014-I-01 invalid price values leave list row and history unchanged',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-price-list-invalid';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-PRICE-INVALID',
        stock: 0,
        price: 12,
      ));
      await store.catalog.setProductBasePriceForList(
        productId: productId,
        priceListId: 'wholesale',
        amount: 8.5,
        currencyCode: 'USD',
      );
      final db = SqliteMigrationManager.database!;
      final before = await db.customSelect(
        'SELECT base_amount, base_currency_code FROM product_prices '
        'WHERE product_id = ? AND price_list_id = ? AND unit_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>('wholesale'),
          Variable<String>('base'),
        ],
      ).getSingle();
      final historyBefore = await db.customSelect(
        'SELECT COUNT(*) AS n FROM product_price_history '
        'WHERE product_id = ? AND price_list_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>('wholesale'),
        ],
      ).getSingle();

      for (final amount in <double>[-0.01, double.nan, double.infinity]) {
        await expectLater(
          store.catalog.setProductBasePriceForList(
            productId: productId,
            priceListId: 'wholesale',
            amount: amount,
            currencyCode: 'USD',
          ),
          throwsArgumentError,
        );
      }
      await expectLater(
        store.catalog.setProductBasePriceForList(
          productId: productId,
          priceListId: 'wholesale',
          amount: 9,
          currencyCode: '  ',
        ),
        throwsArgumentError,
      );

      final after = await db.customSelect(
        'SELECT base_amount, base_currency_code FROM product_prices '
        'WHERE product_id = ? AND price_list_id = ? AND unit_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>('wholesale'),
          Variable<String>('base'),
        ],
      ).getSingle();
      final historyAfter = await db.customSelect(
        'SELECT COUNT(*) AS n FROM product_price_history '
        'WHERE product_id = ? AND price_list_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>('wholesale'),
        ],
      ).getSingle();
      expect(after.read<double>('base_amount'), before.read<double>('base_amount'));
      expect(after.read<String>('base_currency_code'),
          before.read<String>('base_currency_code'));
      expect(historyAfter.read<int>('n'), historyBefore.read<int>('n'));
    },
  );

  test(
    'AUD-T01C-M02-W3-PRD-014-P-01 price viewer cannot edit a product price',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-price-list-permission';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-PRICE-PERMISSION',
        stock: 0,
        price: 12,
      ));
      await store.catalog.setProductBasePriceForList(
        productId: productId,
        priceListId: 'wholesale',
        amount: 8.5,
        currencyCode: 'USD',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-price-viewer',
          fullName: 'Price viewer',
          username: 'm02-w3-price-viewer',
          passwordHash: '',
          roleId: 'm02-w3-price-viewer',
        ),
        currentRole: 'm02-w3-price-viewer',
        permissions: const <String>{AppPermission.productsView},
        rememberLogin: false,
      );

      await expectLater(
        store.catalog.setProductBasePriceForList(
          productId: productId,
          priceListId: 'wholesale',
          amount: 9.25,
          currencyCode: 'USD',
        ),
        throwsStateError,
      );
      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT base_amount FROM product_prices '
        'WHERE product_id = ? AND price_list_id = ? AND unit_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>('wholesale'),
          Variable<String>('base'),
        ],
      ).getSingle();
      expect(persisted.read<double>('base_amount'), 8.5);
      final history = await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS n FROM product_price_history '
        'WHERE product_id = ? AND price_list_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>('wholesale'),
        ],
      ).getSingle();
      expect(history.read<int>('n'), 1);
    },
  );
}
