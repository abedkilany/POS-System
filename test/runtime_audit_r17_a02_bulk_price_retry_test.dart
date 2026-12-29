import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _count(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS count FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return row.read<int>('count');
}

Future<List<QueryRow>> _priceOutboxRows() =>
    SqliteMigrationManager.database!.customSelect('''
      SELECT e.id, e.is_synced,
             (SELECT COUNT(*) FROM pending_sync_changes p WHERE p.event_id = e.id) AS pending_count,
             (SELECT COUNT(*) FROM sync_queue q WHERE q.change_id = e.id) AS queue_count
      FROM sync_events e
      WHERE e.entity_type = 'product_price'
        AND e.entity_id = 'pp_audit-r17-bulk-price_retail_base'
        AND e.operation = 'update'
      ORDER BY e.sequence, e.id
      ''').get();

void main() {
  test(
    'AUD-T01C-R17-A02-PRD015-RI-01 bulk price retry replays one batch and a distinct request adjusts again',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-r17-bulk-price',
        code: 'AUD-R17-BULK-PRICE',
        stock: 0,
        price: 20,
        cost: 4,
      ));
      const requestId = 'audit-r17-bulk-price-request-one';

      final first = await store.catalog.bulkAdjustProductPrices(
        productIds: ['audit-r17-bulk-price'],
        priceListId: 'retail',
        percentage: 10,
        increase: true,
        requestId: requestId,
      );
      final replay = await store.catalog.bulkAdjustProductPrices(
        productIds: ['audit-r17-bulk-price'],
        priceListId: 'retail',
        percentage: 10,
        increase: true,
        requestId: requestId,
      );
      expect(replay.batchId, first.batchId);
      expect(replay.updatedCount, first.updatedCount);
      expect(store.catalog.productPriceFor('audit-r17-bulk-price', 'retail')!.baseAmount, 22);
      expect(await _count(
        'product_price_history',
        'batch_id = ?',
        <Variable<Object>>[Variable<String>(first.batchId)],
      ), 1);
      expect(await _count(
        'sync_events',
        "entity_type = 'product_price' AND entity_id = ? AND operation = 'update'",
        <Variable<Object>>[Variable<String>('pp_audit-r17-bulk-price_retail_base')],
      ), 1);
      expect(await _count(
        'product_prices',
        'id = ?',
        <Variable<Object>>[Variable<String>('pp_audit-r17-bulk-price_retail_base')],
      ), 1);

      await expectLater(
        store.catalog.bulkAdjustProductPrices(
          productIds: ['audit-r17-bulk-price'],
          priceListId: 'retail',
          percentage: 20,
          increase: true,
          requestId: requestId,
        ),
        throwsStateError,
      );
      expect(store.catalog.productPriceFor('audit-r17-bulk-price', 'retail')!.baseAmount, 22);

      final second = await store.catalog.bulkAdjustProductPrices(
        productIds: ['audit-r17-bulk-price'],
        priceListId: 'retail',
        percentage: 10,
        increase: true,
        requestId: 'audit-r17-bulk-price-request-two',
      );
      expect(second.batchId, isNot(first.batchId));
      expect(store.catalog.productPriceFor('audit-r17-bulk-price', 'retail')!.baseAmount, 24.2);
      expect(await _count(
        'product_price_history',
        "product_id = 'audit-r17-bulk-price' AND source = 'bulk'",
        const <Variable<Object>>[],
      ), 2);
      expect(await _count(
        'sync_events',
        "entity_type = 'product_price' AND entity_id = 'pp_audit-r17-bulk-price_retail_base' AND operation = 'update'",
        const <Variable<Object>>[],
      ), 2);

      const concurrentRequestId = 'audit-r17-bulk-price-request-concurrent';
      final concurrentResults = await Future.wait(<Future<dynamic>>[
        store.catalog.bulkAdjustProductPrices(
          productIds: ['audit-r17-bulk-price'],
          priceListId: 'retail',
          percentage: 10,
          increase: true,
          requestId: concurrentRequestId,
        ),
        store.catalog.bulkAdjustProductPrices(
          productIds: ['audit-r17-bulk-price'],
          priceListId: 'retail',
          percentage: 10,
          increase: true,
          requestId: concurrentRequestId,
        ),
      ]);
      expect(concurrentResults[0].batchId, concurrentResults[1].batchId);
      expect(
        store.catalog.productPriceFor('audit-r17-bulk-price', 'retail')!.baseAmount,
        26.62,
      );
      expect(await _count(
        'product_price_history',
        "product_id = 'audit-r17-bulk-price' AND source = 'bulk'",
        const <Variable<Object>>[],
      ), 3);
      expect(await _count(
        'sync_events',
        "entity_type = 'product_price' AND entity_id = 'pp_audit-r17-bulk-price_retail_base' AND operation = 'update'",
        const <Variable<Object>>[],
      ), 3);
      final outboxRows = await _priceOutboxRows();
      expect(outboxRows, hasLength(3));
      for (final row in outboxRows) {
        if (row.read<int>('is_synced') == 1) {
          expect(row.read<int>('pending_count'), 0);
          expect(row.read<int>('queue_count'), 0);
        } else {
          expect(row.read<int>('pending_count'), 1);
          expect(row.read<int>('queue_count'), greaterThan(0));
        }
      }
    },
  );
}
