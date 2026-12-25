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
    },
  );
}
