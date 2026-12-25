import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-012-FA-01 failed session insert leaves a cached session without a durable row',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-count-session-failure',
        code: 'AUD-COUNT-SESSION-FAILURE',
        stock: 0,
        price: 12,
        cost: 7,
      ));
      final database = SqliteMigrationManager.database!;
      const trigger = 'audit_m02_w1_reject_count_session_create';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON inventory_counts
        WHEN NEW.count_no LIKE 'CNT-%'
        BEGIN
          SELECT RAISE(ABORT, 'injected inventory count session persistence failure');
        END;
      ''');

      try {
        await expectLater(
          store.inventory.createInventoryCountSession(
            notes: 'attempted session',
          ),
          throwsA(anything),
        );

        expect(store.inventory.inventoryCountSessions, hasLength(1));
        final cached = store.inventory.inventoryCountSessions.single;
        expect(cached.notes, 'attempted session');
        expect(cached.lines.single.productId, 'audit-count-session-failure');
        expect(store.inventory.activeInventoryCountSession?.id, cached.id);
        final durable =
            await BusinessSqliteStore.readInventoryCounts(database);
        expect(durable.any((row) => row.id == cached.id), isFalse);
        final durableLineCount = await database.customSelect(
          'SELECT COUNT(*) AS row_count FROM inventory_count_lines '
          'WHERE inventory_count_id = ?',
          variables: <Variable<Object>>[Variable<String>(cached.id)],
        ).getSingle();
        expect(durableLineCount.read<int>('row_count'), 0);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
