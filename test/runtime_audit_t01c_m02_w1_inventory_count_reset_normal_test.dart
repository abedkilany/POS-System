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
    'AUD-T01C-M02-W1-INV-014-N-01 reset counted line clears count and preserves stock',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w1-inv014-reset-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W1-INV014',
          stock: 0,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 count reset warehouse',
        code: 'M02-W1-CNT',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 8,
        reason: 'count reset baseline stock',
      );
      final session = await store.inventory.createInventoryCountSession(
        warehouseId: warehouse.id,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: productId,
        countedQty: 5,
        note: 'count before reset',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-inv014-counter',
          fullName: 'Count reset operator',
          username: 'm02-w1-inv014-counter',
          passwordHash: '',
          roleId: 'm02-w1-inv014-counter-role',
        ),
        currentRole: 'Count reset operator',
        permissions: const <String>{AppPermission.inventoryCountsManage},
        rememberLogin: false,
      );

      await store.inventory.resetInventoryCountLine(
        sessionId: session.id,
        productId: productId,
      );

      final durableSession = (await BusinessSqliteStore.readInventoryCounts(
        SqliteMigrationManager.database!,
      )).singleWhere((item) => item.id == session.id);
      final line = durableSession.lines.singleWhere(
        (item) => item.productId == productId,
      );
      expect(durableSession.status, 'open');
      expect(line.isCounted, isFalse);
      expect(line.countedQty, isNull);
      expect(line.note, isEmpty);
      expect(
        await store.inventory.warehouseStockFromSqlite(
          productId,
          warehouseId: warehouse.id,
        ),
        8,
      );
      final durableProduct = await BusinessSqliteStore.readProductById(
        SqliteMigrationManager.database!,
        productId,
      );
      expect(durableProduct?.stock, 8);
    },
  );
}
