import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  test(
    'AUD-T01C-M02-W1-INV-013 count line approval reconciles warehouse stock',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w1-count-handoff-product',
        code: 'M02-W1-COUNT-HANDOFF',
        name: 'M02 W1 count handoff product',
        stock: 0,
        cost: 5,
      );
      await store.catalog.addOrUpdateProduct(product);
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 count handoff warehouse',
        code: 'M02-W1-CHW',
      );
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: warehouse.id,
        quantityDelta: 6,
        reason: 'M02 W1 count handoff fixture',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-count-handoff-operator',
          fullName: 'M02 W1 count handoff operator',
          username: 'm02-w1-count-handoff-operator',
          passwordHash: '',
          roleId: 'm02-w1-count-handoff-operator',
        ),
        currentRole: 'm02-w1-count-handoff-operator',
        permissions: const <String>{AppPermission.inventoryCountsManage},
        rememberLogin: false,
      );
      final session = await store.inventory.createInventoryCountSession(
        warehouseId: warehouse.id,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: product.id,
        countedQty: 4,
        note: 'M02 W1 independent count is four',
      );
      expect(
        await store.inventory.stockForWarehouse(product.id, warehouse.id),
        6,
      );

      await store.inventory.approveInventoryCount(session.id);

      final approved = store.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id);
      final line = approved.lines.singleWhere(
        (item) => item.productId == product.id,
      );
      expect(approved.isApproved, isTrue);
      expect(line.countedQty, 4);
      expect(line.differenceQty, -2);
      expect(await store.inventory.stockForWarehouse(product.id, warehouse.id), 4);
    },
  );
}
