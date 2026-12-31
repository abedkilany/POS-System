import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  test(
    'AUD-T01C-M02-W1-INV-012 count session snapshots the selected warehouse',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w1-count-session-product',
        code: 'M02-W1-COUNT',
        name: 'M02 W1 count session product',
        stock: 0,
        cost: 5,
      );
      await store.catalog.addOrUpdateProduct(product);
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 count session warehouse',
        code: 'M02-W1-CSW',
      );
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'M02 W1 count session snapshot fixture',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-count-manager',
          fullName: 'Count manager',
          username: 'm02-w1-count-manager',
          passwordHash: '',
          roleId: 'm02-w1-count-manager',
        ),
        currentRole: 'm02-w1-count-manager',
        permissions: const <String>{AppPermission.inventoryCountsManage},
        rememberLogin: false,
      );

      final session = await store.inventory.createInventoryCountSession(
        notes: 'M02 W1 count session snapshot',
        warehouseId: warehouse.id,
      );
      final line = session.lines.singleWhere(
        (item) => item.productId == product.id,
      );
      expect(session.warehouseId, warehouse.id);
      expect(session.warehouseName, warehouse.name);
      expect(line.productName, product.name);
      expect(line.snapshotStock, 5);

      final database = SqliteMigrationManager.database!;
      final persistedSession = await database.customSelect(
        '''
        SELECT count_no, warehouse_id, warehouse_name, status, notes
        FROM inventory_counts WHERE id = ?
        ''',
        variables: [Variable<String>(session.id)],
      ).getSingle();
      expect(persistedSession.read<String>('warehouse_id'), warehouse.id);
      expect(persistedSession.read<String>('warehouse_name'), warehouse.name);
      expect(persistedSession.read<String>('status'), 'open');
      expect(persistedSession.read<String>('notes'), 'M02 W1 count session snapshot');
      final persistedLine = await database.customSelect(
        '''
        SELECT product_id, product_name, product_code, snapshot_stock,
               counted_qty
        FROM inventory_count_lines
        WHERE inventory_count_id = ? AND product_id = ?
        ''',
        variables: [
          Variable<String>(session.id),
          Variable<String>(product.id),
        ],
      ).getSingle();
      expect(persistedLine.read<String>('product_name'), product.name);
      expect(persistedLine.read<String>('product_code'), product.code);
      expect(persistedLine.read<double>('snapshot_stock'), 5);
      expect(persistedLine.data['counted_qty'], isNull);
    },
  );
}
