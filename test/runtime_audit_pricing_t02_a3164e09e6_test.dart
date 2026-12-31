// T02 targeted integration: 6fa5de05b2da46594337bf0290201214624cabd9
// Original witness: test/runtime_audit_pricing_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);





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
