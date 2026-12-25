import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-012-FA-01 count session write failure leaves exact memory and SQLite evidence',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final initialSyncEventCount = store.sync.changes.length;
      final initialPendingSyncCount = (await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      ).getSingle())
          .read<int>('row_count');
      await database.customStatement('''
        CREATE TRIGGER w1_reject_inventory_count_insert
        BEFORE INSERT ON inventory_counts
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 inventory count failure');
        END
      ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_inventory_count_insert',
        );
      });

      await expectLater(
        store.inventory.createInventoryCountSession(
          notes: 'injected persistence failure',
        ),
        throwsA(isNotNull),
      );

      await database.customStatement(
        'DROP TRIGGER IF EXISTS w1_reject_inventory_count_insert',
      );
      final inMemory = store.inventory.inventoryCountSessions
          .where((session) => session.notes == 'injected persistence failure')
          .toList(growable: false);
      expect(inMemory, hasLength(1));
      expect(
        store.inventory.activeInventoryCountSession?.id,
        inMemory.single.id,
      );

      final persisted =
          await BusinessSqliteStore.readInventoryCounts(database);
      expect(
        persisted.where(
          (session) => session.notes == 'injected persistence failure',
        ),
        isEmpty,
      );
      final durableRows = await database.customSelect(
        'SELECT COUNT(*) AS count FROM inventory_counts WHERE notes = ?',
        variables: const <Variable<Object>>[
          Variable<String>('injected persistence failure'),
        ],
      ).getSingle();
      expect(durableRows.read<int>('count'), 0);
      expect(store.sync.changes, hasLength(initialSyncEventCount));
      final pendingSyncRows = await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      ).getSingle();
      expect(pendingSyncRows.read<int>('row_count'), initialPendingSyncCount);
    },
  );
}
