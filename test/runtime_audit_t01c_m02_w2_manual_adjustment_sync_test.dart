import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02 manual adjustment records the exact stock movement sync payload', () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm02-w2-adjustment-sync-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'M02-W2-SYNC',
      name: 'Sync adjustment item',
      stock: 0,
      cost: 6,
    ));
    final warehouse = await store.inventory.createWarehouse(name: 'Sync adjustment stock');
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w2-sync-operator',
        fullName: 'Sync adjustment operator',
        username: 'm02-w2-sync-operator',
        passwordHash: '',
        roleId: 'm02-w2-sync-operator',
      ),
      currentRole: 'Sync adjustment operator',
      permissions: const {AppPermission.inventoryCorrectionsManage},
      rememberLogin: false,
    );

    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 2,
      reason: 'Sync correction',
      operationReferenceId: 'm02-w2-sync-op',
    );

    final events = store.sync.changes.where((change) =>
        change.entityType == 'stock_movement' &&
        change.entityId.startsWith('m02-w2-sync-op-') &&
        change.operation == 'adjust').toList();
    expect(events, hasLength(1));
    expect(events.single.payload['movementGroupId'], 'm02-w2-sync-op');
    expect(events.single.payload['productId'], productId);
    expect(events.single.payload['warehouseId'], warehouse.id);
    expect(events.single.payload['quantity'], 2);
    expect(events.single.payload['unitCost'], 6);
    expect(events.single.payload['reason'], 'Sync correction');
  });
}
