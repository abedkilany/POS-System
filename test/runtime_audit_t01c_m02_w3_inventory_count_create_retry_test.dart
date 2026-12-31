import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-012-RI-01 replaying open inventory count creation keeps one session and line',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-count-create-replay-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W3-COUNT-REPLAY',
          name: 'M02 W3 Count Replay Product',
          stock: 0,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 count replay warehouse',
        code: 'M02-W3-CRW',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 7,
        reason: 'M02 count replay snapshot fixture',
        operationReferenceId: 'AUD-T01C-M02-W3-INV012-SEED',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-count-replay-manager',
          fullName: 'M02 W3 Count Replay Manager',
          username: 'm02-w3-count-replay-manager',
          passwordHash: '',
          roleId: 'm02-w3-count-replay-manager-role',
          extraPermissions: <String>{AppPermission.inventoryCountsManage},
        ),
        currentRole: 'm02-w3-count-replay-manager-role',
        permissions: const <String>{AppPermission.inventoryCountsManage},
        rememberLogin: false,
      );

      final db = SqliteMigrationManager.database!;
      final firstSession = await store.inventory.createInventoryCountSession(
        warehouseId: warehouse.id,
        notes: '  replay same count intent  ',
      );
      final preReplay = await db.customSelect(
        'SELECT id, count_no, warehouse_id, status, notes, version, '
        'created_at, updated_at FROM inventory_counts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(firstSession.id)],
      ).getSingle();
      expect(preReplay.read<String>('status'), 'open');
      expect(preReplay.read<String>('notes'), 'replay same count intent');
      final linesBefore = await db.customSelect(
        'SELECT id, snapshot_stock, counted_qty FROM inventory_count_lines '
        'WHERE inventory_count_id = ? AND product_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(firstSession.id),
          const Variable<String>(productId),
        ],
      ).get();
      expect(linesBefore, hasLength(1));
      expect(linesBefore.single.read<double>('snapshot_stock'), 7);
      expect(linesBefore.single.data['counted_qty'], isNull);
      final eventsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        'WHERE entity_id = ?',
        variables: <Variable<Object>>[Variable<String>(firstSession.id)],
      ).getSingle();

      await expectLater(
        store.inventory.createInventoryCountSession(
          warehouseId: warehouse.id,
          notes: '  replay same count intent  ',
        ),
        throwsStateError,
      );

      final sessions = await db.customSelect(
        "SELECT id, count_no, warehouse_id, status, notes, version, "
        "created_at, updated_at FROM inventory_counts "
        "WHERE warehouse_id = ? AND status = 'open' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(warehouse.id)],
      ).get();
      expect(sessions, hasLength(1));
      expect(sessions.single.read<String>('id'), firstSession.id);
      expect(sessions.single.data, preReplay.data);
      final linesAfter = await db.customSelect(
        'SELECT id, snapshot_stock, counted_qty FROM inventory_count_lines '
        'WHERE inventory_count_id = ? AND product_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(firstSession.id),
          const Variable<String>(productId),
        ],
      ).get();
      expect(linesAfter, hasLength(1));
      expect(linesAfter.single.data, linesBefore.single.data);
      final eventsAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        'WHERE entity_id = ?',
        variables: <Variable<Object>>[Variable<String>(firstSession.id)],
      ).getSingle();
      expect(eventsAfter.read<int>('n'), eventsBefore.read<int>('n'));
    },
  );
}
