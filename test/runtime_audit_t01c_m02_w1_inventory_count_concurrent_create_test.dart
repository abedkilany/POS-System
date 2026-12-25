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
      final durableOpenIds = await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM inventory_counts WHERE status = 'open' ORDER BY id",
      ).get();
      expect(durableOpenIds, hasLength(2));
      expect(
        durableOpenIds.map((row) => row.read<String>('id')).toSet(),
        results.map((session) => session.id).toSet(),
      );
      final durableSessions = await SqliteMigrationManager.database!.customSelect(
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
    },
  );
}
