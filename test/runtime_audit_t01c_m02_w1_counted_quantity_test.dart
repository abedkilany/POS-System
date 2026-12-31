import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  test(
    'AUD-T01C-M02-W1-INV-013 counted quantity updates its open count line',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w1-counted-quantity-product',
        code: 'M02-W1-COUNTED',
        name: 'M02 W1 counted quantity product',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 counted quantity warehouse',
        code: 'M02-W1-CQW',
      );
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: warehouse.id,
        quantityDelta: 6,
        reason: 'M02 W1 counted quantity fixture',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-count-operator',
          fullName: 'M02 W1 count operator',
          username: 'm02-w1-count-operator',
          passwordHash: '',
          roleId: 'm02-w1-count-operator',
        ),
        currentRole: 'm02-w1-count-operator',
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
        note: 'M02 W1 physical count is four',
      );

      final updated = store.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id);
      final line = updated.lines.singleWhere(
        (item) => item.productId == product.id,
      );
      expect(updated.isOpen, isTrue);
      expect(line.snapshotStock, 6);
      expect(line.countedQty, 4);
      expect(line.countedBy, 'M02 W1 count operator');
      expect(line.note, 'M02 W1 physical count is four');
      expect(line.countedAt, isNotNull);
    },
  );

  test(
    'AUD-T01C-M02-W1-INV-013 replaying the same count intent keeps one line',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w1-count-replay-product',
        code: 'M02-W1-COUNT-REPLAY',
        name: 'M02 W1 count replay product',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 count replay warehouse',
        code: 'M02-W1-CRW',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-count-replay-operator',
          fullName: 'M02 W1 count replay operator',
          username: 'm02-w1-count-replay-operator',
          passwordHash: '',
          roleId: 'm02-w1-count-replay-operator',
        ),
        currentRole: 'm02-w1-count-replay-operator',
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
        note: 'same replayed intent',
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: product.id,
        countedQty: 4,
        note: 'same replayed intent',
      );

      final lineRows = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT COUNT(*) AS line_count, MIN(counted_qty) AS counted_qty,
               MIN(note) AS note
        FROM inventory_count_lines
        WHERE inventory_count_id = ? AND product_id = ?
        ''',
        variables: [
          Variable<String>(session.id),
          Variable<String>(product.id),
        ],
      ).getSingle();
      expect(lineRows.read<int>('line_count'), 1);
      expect(lineRows.read<double>('counted_qty'), 4);
      expect(lineRows.read<String>('note'), 'same replayed intent');
      final sessionAfterReplay = store.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id);
      expect(sessionAfterReplay.isOpen, isTrue);
      expect(sessionAfterReplay.lines, hasLength(1));
    },
  );

  test(
    'AUD-T01C-M02-W1-INV-013 reset counted line restores its snapshot',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w1-count-reversal-product',
        code: 'M02-W1-COUNT-REVERSAL',
        name: 'M02 W1 count reversal product',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 count reversal warehouse',
        code: 'M02-W1-CRW',
      );
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: warehouse.id,
        quantityDelta: 6,
        reason: 'M02 W1 count reversal fixture',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-count-reversal-operator',
          fullName: 'M02 W1 count reversal operator',
          username: 'm02-w1-count-reversal-operator',
          passwordHash: '',
          roleId: 'm02-w1-count-reversal-operator',
        ),
        currentRole: 'm02-w1-count-reversal-operator',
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
        note: 'temporary count before reset',
      );
      var line = store.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id)
          .lines
          .singleWhere((item) => item.productId == product.id);
      expect(line.countedQty, 4);
      expect(line.snapshotStock, 6);
      expect(line.note, 'temporary count before reset');

      await store.inventory.resetInventoryCountLine(
        sessionId: session.id,
        productId: product.id,
      );

      final restoredSession = store.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id);
      line = restoredSession.lines.singleWhere(
        (item) => item.productId == product.id,
      );
      expect(restoredSession.isOpen, isTrue);
      expect(line.snapshotStock, 6);
      expect(line.countedQty, isNull);
      expect(line.countedAt, isNull);
      expect(line.countedBy, isEmpty);
      expect(line.note, isEmpty);
      expect(
        await store.inventory.stockForWarehouse(product.id, warehouse.id),
        6,
      );
    },
  );
}
