import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-012-C-01 overlapping count creates expose session cardinality',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-concurrent-count-product',
        code: 'M02-W1-CONCURRENT-COUNT',
        stock: 4,
      ));
      final database = SqliteMigrationManager.database!;
      final pendingBefore = await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      ).getSingle();
      final syncEventsBefore = await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_events',
      ).getSingle();

      // Both calls pass the active-session guard before the awaited SQLite
      // stock snapshot can resume and publish either new session.
      final results = await Future.wait([
        store.inventory.createInventoryCountSession(
          notes: 'first overlapping count create',
        ),
        store.inventory.createInventoryCountSession(
          notes: 'second overlapping count create',
        ),
      ]);

      expect(results, hasLength(2));
      expect(results.map((session) => session.id).toSet(), hasLength(2));
      expect(
        store.inventory.inventoryCountSessions
            .where((session) => session.isOpen)
            .map((session) => session.id)
            .toSet(),
        hasLength(2),
      );
      final durableOpenIds = await database.customSelect(
        "SELECT id FROM inventory_counts WHERE status = 'open' ORDER BY id",
      ).get();
      expect(durableOpenIds, hasLength(2));
      expect(
        durableOpenIds.map((row) => row.read<String>('id')).toSet(),
        results.map((session) => session.id).toSet(),
      );
      final durableSessions = await database.customSelect(
        '''SELECT id, notes, status FROM inventory_counts
           WHERE id IN (?, ?) ORDER BY notes''',
        variables: <Variable<Object>>[
          Variable<String>(results[0].id),
          Variable<String>(results[1].id),
        ],
      ).get();
      expect(durableSessions, hasLength(2));
      expect(
        durableSessions.map((row) => row.read<String>('notes')).toList(),
        <String>[
          'first overlapping count create',
          'second overlapping count create',
        ],
      );
      expect(
        durableSessions.every((row) => row.read<String>('status') == 'open'),
        isTrue,
      );
      final trackedProductIds = store.catalog.stockTrackedProducts
          .map((product) => product.id)
          .toSet();
      expect(trackedProductIds, contains('m02-w1-concurrent-count-product'));
      final sourceStockRows = await database.customSelect(
        '''SELECT product_id, COALESCE(SUM(quantity), 0) AS quantity
           FROM warehouse_inventory
           WHERE store_id = ? AND warehouse_id = ?
           GROUP BY product_id''',
        variables: <Variable<Object>>[
          Variable<String>(store.appIdentity.storeId),
          Variable<String>(results.first.warehouseId),
        ],
      ).get();
      final sourceStockByProduct = <String, double>{
        for (final row in sourceStockRows)
          row.read<String>('product_id'): row.read<double>('quantity'),
      };
      final durableLines = await database.customSelect(
        '''SELECT inventory_count_id, product_id, snapshot_stock
           FROM inventory_count_lines
           WHERE inventory_count_id IN (?, ?) ORDER BY inventory_count_id, product_id''',
        variables: <Variable<Object>>[
          Variable<String>(results[0].id),
          Variable<String>(results[1].id),
        ],
      ).get();
      expect(durableLines, hasLength(trackedProductIds.length * 2));
      for (final result in results) {
        final lines = durableLines
            .where((row) => row.read<String>('inventory_count_id') == result.id)
            .toList();
        expect(lines, hasLength(trackedProductIds.length));
        expect(
          lines.map((row) => row.read<String>('product_id')).toSet(),
          trackedProductIds,
        );
        for (final line in lines) {
          final productId = line.read<String>('product_id');
          expect(
            line.read<double>('snapshot_stock'),
            sourceStockByProduct[productId] ?? 0,
          );
        }
      }
      final pendingAfter = await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      ).getSingle();
      final syncEventsAfter = await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_events',
      ).getSingle();
      expect(
        pendingAfter.read<int>('row_count'),
        pendingBefore.read<int>('row_count'),
      );
      expect(
        syncEventsAfter.read<int>('row_count'),
        syncEventsBefore.read<int>('row_count'),
      );
    },
  );
}
