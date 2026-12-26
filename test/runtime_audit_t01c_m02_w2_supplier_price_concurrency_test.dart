import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-PRD-020-C-01 concurrent supplier cost edits expose stale history postimage',
    () async {
      final AppStore store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'w2-prd020-concurrency-product',
        code: 'W2-PRD020-CONCURRENCY',
        stock: 5,
        price: 17,
        cost: 6,
      );
      await store.catalog.addOrUpdateProduct(product);
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: 'w2-prd020-concurrency-supplier',
          name: 'W2 concurrency supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      const priceId = 'w2-prd020-concurrency-price';
      final initial = SupplierProductPrice(
        id: priceId,
        productId: product.id,
        supplierId: 'w2-prd020-concurrency-supplier',
        cost: 2,
      );
      await store.commerce.addOrUpdateSupplierProductPrice(initial);
      final db = SqliteMigrationManager.database!;
      final eventsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'supplier_product_price' "
        "AND entity_id = ? AND operation = 'update'",
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();

      await Future.wait<void>(<Future<void>>[
        store.commerce.addOrUpdateSupplierProductPrice(
          initial.copyWith(cost: 2.5),
        ),
        store.commerce.addOrUpdateSupplierProductPrice(
          initial.copyWith(cost: 3.5),
        ),
      ]);

      final cached = store.commerce.supplierProductPriceFor(
        productId: product.id,
        supplierId: initial.supplierId,
      )!;
      expect(cached.cost, 3.5);
      expect(cached.version, 3);
      expect(cached.priceHistory, hasLength(1));
      expect(cached.priceHistory.single.oldCost, 2.5);
      expect(cached.priceHistory.single.newCost, 3.5);
      final durable = await db.customSelect(
        '''SELECT cost, version, price_history_json
           FROM supplier_product_prices WHERE id = ? AND deleted_at = '' ''',
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();
      expect(durable.read<double>('cost'), cached.cost);
      expect(durable.read<int>('version'), cached.version);
      final durableHistory =
          jsonDecode(durable.read<String>('price_history_json')) as List<dynamic>;
      expect(durableHistory, hasLength(1));
      final retainedHistory = durableHistory.single as Map<String, dynamic>;
      expect(retainedHistory['oldCost'], 2.5);
      expect(retainedHistory['newCost'], 3.5);
      expect(
        durableHistory
            .map((entry) =>
                ((entry as Map<String, dynamic>)['newCost'] as num)
                    .toDouble())
            .single,
        3.5,
      );
      final eventsAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'supplier_product_price' "
        "AND entity_id = ? AND operation = 'update'",
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();
      expect(
        eventsAfter.read<int>('n') - eventsBefore.read<int>('n'),
        2,
      );
      final updateEvents = await db.customSelect(
        "SELECT id, payload_json FROM sync_events "
        "WHERE entity_type = 'supplier_product_price' "
        "AND entity_id = ? AND operation = 'update' ORDER BY sequence ASC",
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).get();
      expect(updateEvents, hasLength(2));
      final updatePayloads = updateEvents
          .map((event) =>
              jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>)
          .toList(growable: false);
      expect(
        updatePayloads.map((payload) => payload['cost']).toList(),
        <double>[2.5, 3.5],
      );
      final firstEventHistory =
          (updatePayloads[0]['priceHistory'] as List<dynamic>).single
              as Map<String, dynamic>;
      expect(firstEventHistory['oldCost'], 2);
      expect(firstEventHistory['newCost'], 2.5);
      final secondEventHistory =
          (updatePayloads[1]['priceHistory'] as List<dynamic>).single
              as Map<String, dynamic>;
      expect(secondEventHistory['oldCost'], 2.5);
      expect(secondEventHistory['newCost'], 3.5);
      for (final event in updateEvents) {
        final eventId = event.read<String>('id');
        expect(
          (await db.customSelect(
            'SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = ?',
            variables: <Variable<Object>>[Variable<String>(eventId)],
          ).getSingle()).read<int>('n'),
          1,
        );
        expect(
          (await db.customSelect(
            'SELECT COUNT(*) AS n FROM sync_queue WHERE change_id = ?',
            variables: <Variable<Object>>[Variable<String>(eventId)],
          ).getSingle()).read<int>('n'),
          1,
        );
      }
    },
  );
}
