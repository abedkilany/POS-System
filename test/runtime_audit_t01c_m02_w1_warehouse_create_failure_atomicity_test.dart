import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-001-FA-01 warehouse insert failure compares memory durable row and event',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-warehouse-failure-manager',
          fullName: 'Warehouse failure manager',
          username: 'm02-w1-warehouse-failure-manager',
          passwordHash: '',
          roleId: 'm02-w1-warehouse-failure-manager',
        ),
        currentRole: 'm02-w1-warehouse-failure-manager',
        permissions: const <String>{AppPermission.inventoryWarehousesManage},
        rememberLogin: false,
      );
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w1_reject_warehouse_failure_insert
        BEFORE INSERT ON warehouses
        WHEN NEW.name = 'M02 W1 injected warehouse failure'
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 warehouse write failure');
        END
      ''');
      await database.customStatement('''
        CREATE TRIGGER w1_reject_warehouse_failure_update
        BEFORE UPDATE OF name ON warehouses
        WHEN OLD.name = 'M02 W1 injected warehouse failure'
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 warehouse write failure');
        END
      ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_warehouse_failure_insert',
        );
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_warehouse_failure_update',
        );
      });

      await expectLater(
        store.inventory.createWarehouse(
          name: 'M02 W1 injected warehouse failure',
          code: 'M02-W1-WH-FAIL',
        ),
        throwsA(isNotNull),
      );

      final memoryWarehouse = store.inventory.warehouses.singleWhere(
        (warehouse) => warehouse.name == 'M02 W1 injected warehouse failure',
      );
      expect(memoryWarehouse.code, 'M02-W1-WH-FAIL');
      expect(
        store.sync.changes.any((change) =>
            change.entityType == 'warehouse' &&
            change.entityId == memoryWarehouse.id &&
            change.operation == 'create'),
        isTrue,
      );
      final durableWarehouses = await BusinessSqliteStore.readWarehouses(database);
      expect(
        durableWarehouses.any((warehouse) => warehouse.id == memoryWarehouse.id),
        isFalse,
      );
      final durableEvents = await database.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'warehouse' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(memoryWarehouse.id)],
      ).get();
      expect(durableEvents, isEmpty);
      final durablePendingChanges = await database.customSelect(
        '''SELECT event_id FROM pending_sync_changes
           WHERE entity_type = 'warehouse' AND entity_id = ?''',
        variables: <Variable<Object>>[Variable<String>(memoryWarehouse.id)],
      ).get();
      expect(durablePendingChanges, isEmpty);
    },
  );
}
