import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('replaying the same open-order edit keeps one queued update',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm02-manager-order-raw',
        code: 'M02-ORDER-RAW',
        name: 'M02 manager raw material',
        stock: 0,
        cost: 3,
      ),
    );
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm02-manager-order-output',
        code: 'M02-ORDER-OUT',
        name: 'M02 manager finished good',
        stock: 0,
        cost: 0,
      ),
    );
    final bom = await store.inventory.createBillOfMaterials(
      name: 'M02 manager order recipe',
      outputProductId: 'm02-manager-order-output',
      outputQuantity: 2,
      components: const <BillOfMaterialsLine>[
        BillOfMaterialsLine(
          productId: 'm02-manager-order-raw',
          productName: 'M02 raw',
          quantity: 1,
          unitCost: 3,
        ),
      ],
    );
    final raw = await store.inventory.createWarehouse(name: 'M02 order raw');
    final finished =
        await store.inventory.createWarehouse(name: 'M02 order finished');
    final order = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 2,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-manager-admin',
        fullName: 'M02 Admin',
        username: 'm02-manager-admin',
        passwordHash: '',
        roleId: 'Admin',
      ),
      currentRole: 'Admin',
      permissions: Set<String>.from(AppPermission.all),
      rememberLogin: false,
    );

    Future<void> replay() async {
      await store.inventory.updateManufacturingOrder(
        id: order.id,
        bomId: bom.id,
        quantity: 5,
        rawMaterialsWarehouseId: raw.id,
        rawMaterialsWarehouseName: raw.name,
        finishedGoodsWarehouseId: finished.id,
        finishedGoodsWarehouseName: finished.name,
        notes: 'same logical edit',
      );
    }

    await replay();
    await replay();

    final durable = await SqliteMigrationManager.database!.customSelect(
      'SELECT bom_id, quantity, notes FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    expect(durable.data['bom_id'], bom.id);
    expect(durable.data['quantity'], 5);
    expect(durable.data['notes'], 'same logical edit');
    final queuedUpdates = store.sync.changes
        .where((change) =>
            change.entityType == 'manufacturing_order' &&
            change.entityId == order.id &&
            change.operation == 'update')
        .toList(growable: false);
    // The central retry oracle defines a single observable update command for
    // this same-intent replay. The SQLite route does not flush this queue.
    expect(queuedUpdates, hasLength(1));
    expect(queuedUpdates.single.payload['quantity'], 5);
    expect(queuedUpdates.single.payload['notes'], 'same logical edit');
  });
}
