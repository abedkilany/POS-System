import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-001-FA-01 failed warehouse insert leaves cache ahead of SQLite',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const trigger = 'audit_m02_w1_reject_warehouse_create';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON warehouses
        WHEN NEW.code = 'AUD-WAREHOUSE-FAILURE'
        BEGIN
          SELECT RAISE(ABORT, 'injected warehouse persistence failure');
        END;
      ''');

      try {
        await expectLater(
          store.inventory.createWarehouse(
            name: 'Audit warehouse failure',
            code: 'AUD-WAREHOUSE-FAILURE',
          ),
          throwsA(anything),
        );

        final cached = store.inventory.warehouses
            .singleWhere((row) => row.code == 'AUD-WAREHOUSE-FAILURE');
        final durable = await BusinessSqliteStore.readWarehouses(database);
        expect(cached.name, 'Audit warehouse failure');
        expect(
          durable.any((row) => row.id == cached.id),
          isFalse,
        );
        final syncRows = await database.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'warehouse' AND entity_id = ?",
          variables: <Variable<Object>>[Variable<String>(cached.id)],
        ).getSingle();
        expect((syncRows.data['n'] as num).toInt(), 0);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
