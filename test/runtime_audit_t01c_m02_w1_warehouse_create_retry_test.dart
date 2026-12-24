import 'package:drift/drift.dart';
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
    'M02-W1 replayed warehouse create keeps one durable identity and event',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-warehouse-retry-manager',
          fullName: 'Warehouse retry manager',
          username: 'm02-w1-warehouse-retry-manager',
          passwordHash: '',
          roleId: 'm02-w1-warehouse-retry-manager',
        ),
        currentRole: 'm02-w1-warehouse-retry-manager',
        permissions: const <String>{AppPermission.inventoryWarehousesManage},
        rememberLogin: false,
      );

      final created = await store.inventory.createWarehouse(
        name: 'M02 W1 retry warehouse',
        code: 'M02-W1-RETRY-WH',
      );
      await expectLater(
        store.inventory.createWarehouse(
          name: 'M02 W1 retry warehouse',
          code: 'M02-W1-RETRY-WH',
        ),
        throwsArgumentError,
      );

      final durableWarehouses = await BusinessSqliteStore.readWarehouses(database);
      final matchingRows = durableWarehouses
          .where((warehouse) => warehouse.name == 'M02 W1 retry warehouse')
          .toList();
      expect(matchingRows, hasLength(1));
      expect(matchingRows.single.id, created.id);
      expect(matchingRows.single.code, 'M02-W1-RETRY-WH');
      final syncEvents = await database.customSelect(
        '''
        SELECT operation, entity_id FROM sync_events
        WHERE entity_type = 'warehouse' AND entity_id = ?
        ORDER BY sequence, created_at, id
        ''',
        variables: [Variable<String>(created.id)],
      ).get();
      expect(syncEvents, hasLength(1));
      expect(syncEvents.single.read<String>('operation'), 'create');
      expect(syncEvents.single.read<String>('entity_id'), created.id);
    },
  );
}
