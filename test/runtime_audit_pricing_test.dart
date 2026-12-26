import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('retail and wholesale prices remain independent and retain history', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'audit-price', code: 'AUD-PRICE', stock: 0, price: 12, cost: 7));
    for (final row in <(String, double)>[
      ('retail', 12), ('wholesale', 9), ('wholesale_bulk', 7)
    ]) {
      await store.catalog.setProductBasePriceForList(productId: 'audit-price',
        priceListId: row.$1, amount: row.$2, currencyCode: ' usd ');
    }
    await store.catalog.setProductBasePriceForList(productId: 'audit-price',
      priceListId: 'wholesale', amount: 8.5, currencyCode: 'USD');
    expect(store.catalog.productPriceFor('audit-price', 'retail')!.baseAmount, 12);
    expect(store.catalog.productPriceFor('audit-price', 'wholesale')!.baseAmount, 8.5);
    expect(store.catalog.productPriceFor('audit-price', 'wholesale_bulk')!.baseAmount, 7);
    final history = await store.catalog.productPriceHistoryForProduct('audit-price');
    expect(history.any((h) => h.priceListId == 'wholesale' &&
      h.oldAmount == 9 && h.newAmount == 8.5 && h.currencyCode == 'USD'), isTrue);
    final before = history.length;
    await store.catalog.setProductBasePriceForList(productId: 'audit-price',
      priceListId: 'wholesale', amount: 8.5, currencyCode: 'USD');
    expect((await store.catalog.productPriceHistoryForProduct('audit-price')).length, before);
  });

  test('bulk adjustment deduplicates IDs and preserves other price lists', () async {
    final store = await support.readyPhase5SqliteStore();
    for (final id in ['a', 'b', 'c']) {
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: id, code: 'AUD-$id', stock: 0, price: 10, cost: 2));
    }
    await store.catalog.setProductBasePriceForList(productId: 'a',
      priceListId: 'wholesale', amount: 8, currencyCode: 'USD');
    await store.catalog.setProductBasePriceForList(productId: 'b',
      priceListId: 'wholesale', amount: 20, currencyCode: 'USD');
    final result = await store.catalog.bulkAdjustProductPrices(
      productIds: ['a', 'a', 'b', 'missing'], priceListId: 'wholesale',
      percentage: 10, increase: false);
    expect(result.updatedCount, 2);
    expect(result.skippedMissingPriceCount, 1);
    expect(store.catalog.productPriceFor('a', 'wholesale')!.baseAmount, 7.2);
    expect(store.catalog.productPriceFor('b', 'wholesale')!.baseAmount, 18);
    expect(store.catalog.productPriceFor('a', 'retail')!.baseAmount, 10);
    final history = await store.catalog.productPriceHistoryForProduct('a');
    expect(history.any((h) => h.batchId == result.batchId &&
      h.oldAmount == 8 && h.newAmount == 7.2), isTrue);
  });

  test(
    'AUD-T01C-M02-W2-PRD-015-RI-01 replaying the same bulk price intent records both durable adjustments',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'w2-prd-015-replay',
          code: 'W2-PRD-015',
          stock: 0,
          price: 10,
          cost: 2,
        ),
      );
      await store.catalog.setProductBasePriceForList(
        productId: 'w2-prd-015-replay',
        priceListId: 'retail',
        amount: 10,
        currencyCode: 'USD',
      );

      final first = await store.catalog.bulkAdjustProductPrices(
        productIds: const <String>['w2-prd-015-replay'],
        priceListId: 'retail',
        percentage: 10,
        increase: true,
      );
      final second = await store.catalog.bulkAdjustProductPrices(
        productIds: const <String>['w2-prd-015-replay'],
        priceListId: 'retail',
        percentage: 10,
        increase: true,
      );
      expect(first.updatedCount, 1);
      expect(second.updatedCount, 1);
      expect(first.batchId, isNot(second.batchId));

      final db = SqliteMigrationManager.database!;
      final durablePrice = await db.customSelect(
        '''
        SELECT base_amount FROM product_prices
        WHERE product_id = ? AND price_list_id = 'retail' AND unit_id = 'base'
        ''',
        variables: const <Variable<Object>>[
          Variable<String>('w2-prd-015-replay'),
        ],
      ).getSingle();
      expect(durablePrice.read<double>('base_amount'), 12.1);

      final durableHistory = await db.customSelect(
        '''
        SELECT old_amount, new_amount, source, batch_id
        FROM product_price_history
        WHERE product_id = ? AND source = 'bulk'
          AND batch_id IN (?, ?)
        ORDER BY batch_id, old_amount
        ''',
        variables: <Variable<Object>>[
          const Variable<String>('w2-prd-015-replay'),
          Variable<String>(first.batchId),
          Variable<String>(second.batchId),
        ],
      ).get();
      expect(durableHistory, hasLength(2));
      expect(
        durableHistory.map((row) => row.read<String>('batch_id')).toSet(),
        <String>{first.batchId, second.batchId},
      );
      final oldToNew = durableHistory
          .map((row) => (
                (row.data['old_amount'] as num).toDouble(),
                (row.data['new_amount'] as num).toDouble(),
              ))
          .toSet();
      expect(oldToNew, <(double, double)>{(10, 11), (11, 12.1)});
    },
  );

  test('invalid bulk changes do not alter prices or history', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'a', code: 'AUD-A', stock: 0, price: 10, cost: 2));
    final before = (await store.catalog.productPriceHistoryForProduct('a')).length;
    for (final percentage in <double>[0, -1, double.nan, double.infinity, 101]) {
      await expectLater(store.catalog.bulkAdjustProductPrices(productIds: ['a'],
        priceListId: 'retail', percentage: percentage, increase: false),
        throwsArgumentError);
    }
    await expectLater(store.catalog.bulkAdjustProductPrices(productIds: ['a'],
      priceListId: 'unknown', percentage: 10, increase: true), throwsArgumentError);
    expect(store.catalog.productPriceFor('a', 'retail')!.baseAmount, 10);
    expect((await store.catalog.productPriceHistoryForProduct('a')).length, before);
  });

  test('currency overrides are isolated and removal deactivates the override', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'a', code: 'AUD-A', stock: 0, price: 10, cost: 2));
    final price = store.catalog.productPriceFor('a', 'retail')!;
    await store.catalog.setProductPriceOverride(productPriceId: price.id,
      currencyCode: 'lbp', amount: 900000);
    final override = store.catalog.productPriceOverrideFor(price, 'LBP')!;
    expect(override.amount, 900000);
    expect(override.isActive, isTrue);
    expect(store.catalog.productPriceOverrideFor(price, 'EUR'), isNull);
    final persistedActive = (await BusinessSqliteStore.readProductPriceOverrides(
      SqliteMigrationManager.database!,
    )).singleWhere((row) => row.productPriceId == price.id);
    expect(persistedActive.currencyCode, 'LBP');
    expect(persistedActive.amount, 900000);
    expect(persistedActive.isActive, isTrue);

    await store.catalog.removeProductPriceOverride(price.id, 'lbp');
    expect(store.catalog.productPriceOverrideFor(price, 'LBP')?.isActive ?? false, isFalse);
    expect(store.catalog.productPriceFor('a', 'retail')!.baseAmount, 10);
    final persistedInactive = (await BusinessSqliteStore.readProductPriceOverrides(
      SqliteMigrationManager.database!,
    )).singleWhere((row) => row.productPriceId == price.id);
    expect(persistedInactive.isActive, isFalse);
    expect(persistedInactive.amount, 900000);
  });

  test(
    'AUD-T01C-M02-W2-PRD-017-FA-01 failed currency override write exposes cache ahead of SQLite',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w2-override-failure-product',
        code: 'M02-W2-OVERRIDE-FAILURE',
        stock: 0,
        price: 10,
        cost: 2,
      ));
      final price = store.catalog.productPriceFor(
        'm02-w2-override-failure-product',
        'retail',
      )!;
      final db = SqliteMigrationManager.database!;
      final durableOverrideCountBefore = await db.customSelect(
        'SELECT COUNT(*) AS n FROM product_price_overrides '
        'WHERE product_price_id = ? AND currency_code = ?',
        variables: <Variable<Object>>[
          Variable<String>(price.id),
          const Variable<String>('LBP'),
        ],
      ).getSingle();
      const trigger = 'w2_reject_price_override_insert';
      await db.customStatement('''
        CREATE TRIGGER $trigger BEFORE INSERT ON product_price_overrides
        WHEN NEW.product_price_id = '${price.id}' AND NEW.currency_code = 'LBP'
        BEGIN SELECT RAISE(ABORT, 'injected W2 price override failure'); END;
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
        final cached = store.catalog.productPriceOverrideFor(price, 'LBP');
        expect(cached, isNotNull);
        expect(cached!.amount, 900000);
        expect(cached.isActive, isTrue);
        final durable = await BusinessSqliteStore.readProductPriceOverrides(db);
        expect(
          durable.where((row) =>
              row.productPriceId == price.id && row.currencyCode == 'LBP'),
          isEmpty,
        );
        final directDurableOverrideCount = await db.customSelect(
          'SELECT COUNT(*) AS n FROM product_price_overrides '
          'WHERE product_price_id = ? AND currency_code = ?',
          variables: <Variable<Object>>[
            Variable<String>(price.id),
            const Variable<String>('LBP'),
          ],
        ).getSingle();
        expect(
          directDurableOverrideCount.read<int>('n'),
          durableOverrideCountBefore.read<int>('n'),
        );
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );

  test(
    'AUD-T01C-M02-W2-PRD-017-SYNC removed price override is serialized in the store snapshot',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w2-override-sync-product',
        code: 'M02-W2-OVERRIDE-SYNC',
        stock: 0,
        price: 10,
        cost: 2,
      ));
      final price = store.catalog.productPriceFor(
        'm02-w2-override-sync-product',
        'retail',
      )!;
      await store.catalog.setProductPriceOverride(
        productPriceId: price.id,
        currencyCode: ' lbp ',
        amount: 900000,
      );
      final overrideId =
          store.catalog.productPriceOverrideFor(price, 'LBP')!.id;
      await store.catalog.removeProductPriceOverride(price.id, 'lbp');

      final chunks = await store.sync.exportSnapshotChunks(kind: 'full_store');
      final payload = store.sync.snapshotPayloadFromChunks(chunks);
      final overrides = (payload['productPriceOverrides'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final serializedOverride = overrides.singleWhere(
        (row) => row['productPriceId'] == price.id,
      );
      expect(serializedOverride['id'], overrideId);
      expect(serializedOverride['productPriceId'], price.id);
      expect(serializedOverride['currencyCode'], 'LBP');
      expect(serializedOverride['amount'], 900000);
      expect(serializedOverride['isActive'], isFalse);
    },
  );

  test(
    'AUD-T01C-M02-W2-PRD-017 concurrent same-currency override updates stay coherent',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w2-override-concurrency-product',
        code: 'M02-W2-OVERRIDE-CONCURRENCY',
        stock: 0,
        price: 10,
        cost: 2,
      ));
      final price = store.catalog.productPriceFor(
        'm02-w2-override-concurrency-product',
        'retail',
      )!;

      await Future.wait(<Future<void>>[
        store.catalog.setProductPriceOverride(
          productPriceId: price.id,
          currencyCode: 'lbp',
          amount: 900000,
        ),
        store.catalog.setProductPriceOverride(
          productPriceId: price.id,
          currencyCode: ' LBP ',
          amount: 950000,
        ),
      ]);

      final cached = store.catalog.productPriceOverrideFor(price, 'LBP');
      expect(cached, isNotNull);
      expect(<double>{900000, 950000}, contains(cached!.amount));
      final persisted = await BusinessSqliteStore.readProductPriceOverrides(
        SqliteMigrationManager.database!,
      );
      final matching = persisted
          .where((item) =>
              item.productPriceId == price.id && item.currencyCode == 'LBP')
          .toList();
      expect(matching, hasLength(1));
      expect(matching.single.id, cached.id);
      expect(matching.single.amount, cached.amount);
      expect(matching.single.isActive, isTrue);
    },
  );
}
