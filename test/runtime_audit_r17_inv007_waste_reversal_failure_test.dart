import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _count(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-INV007-FA-01 failed waste reversal preserves batch, journal, cache and outbox preimages and can retry',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'r17-inv007-waste-product',
          code: 'R17-INV007-WASTE',
          stock: 0,
          cost: 5,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'R17 INV007 waste warehouse',
        code: 'R17-I7W',
      );
      await store.inventory.adjustStock(
        productId: 'r17-inv007-waste-product',
        warehouseId: warehouse.id,
        quantityDelta: 7,
        reason: 'R17 INV007 opening stock',
        operationReferenceId: 'AUD-T01C-R17-INV007-OPEN',
      );
      await store.inventory.recordWasteLoss(
        productId: 'r17-inv007-waste-product',
        warehouseId: warehouse.id,
        quantity: 2,
        reason: 'R17 failure witness waste',
      );
      final original = store.inventory.stockMovements.singleWhere(
        (movement) =>
            movement.productId == 'r17-inv007-waste-product' &&
            movement.type == 'waste',
      );
      final groupId = original.movementGroupId.isEmpty
          ? original.id
          : original.movementGroupId;
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-inv007-waste-manager',
          fullName: 'R17 INV007 Waste Manager',
          username: 'r17-inv007-waste-manager',
          passwordHash: '',
          roleId: 'r17-inv007-waste-manager-role',
          extraPermissions: <String>{AppPermission.inventoryWasteManage},
        ),
        currentRole: 'r17-inv007-waste-manager-role',
        permissions: const <String>{AppPermission.inventoryWasteManage},
        rememberLogin: false,
      );

      final db = SqliteMigrationManager.database!;
      Future<Map<String, List<Map<String, dynamic>>>> snapshot() async {
        final result = <String, List<Map<String, dynamic>>>{};
        for (final table in <String>[
          'inventory_batches',
          'inventory_batch_balances',
          'warehouse_inventory',
          'inventory_stock_deficits',
          'inventory_deficit_settlements',
          'inventory_cost_layers',
          'stock_movements',
          'stock_operations',
          'journal_entries',
          'journal_lines',
          'account_transactions',
          'pending_sync_changes',
          'sync_events',
          'sync_queue',
        ]) {
          final rows = await db.customSelect('SELECT * FROM $table').get();
          final values = rows.map((row) => row.data).toList()
            ..sort((a, b) => a.toString().compareTo(b.toString()));
          result[table] = values;
        }
        return result;
      }

      final durableBefore = await snapshot();
      final cachedStockBefore = store.catalog.stockTrackedProducts
          .singleWhere((product) => product.id == 'r17-inv007-waste-product')
          .stock;
      final cachedMovementIdsBefore = store.inventory.stockMovements
          .map((movement) => movement.id)
          .toSet();
      expect(cachedStockBefore, 5);

      await db.customStatement('''
        CREATE TEMP TRIGGER r17_fail_waste_reversal_journal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'inventory_waste_reversal'
          AND NEW.reference_id = '$groupId'
        BEGIN
          SELECT RAISE(ABORT, 'injected R17 waste reversal journal failure');
        END
      ''');
      try {
        await expectLater(
          store.inventory.reverseWasteLossGroup(original.id),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected R17 waste reversal journal failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS r17_fail_waste_reversal_journal',
        );
      }

      expect(await snapshot(), durableBefore);
      expect(
        store.catalog.stockTrackedProducts
            .singleWhere((product) => product.id == 'r17-inv007-waste-product')
            .stock,
        cachedStockBefore,
      );
      expect(
        store.inventory.stockMovements.map((movement) => movement.id).toSet(),
        cachedMovementIdsBefore,
      );
      expect(
        await store.inventory.totalStockFromSqlite('r17-inv007-waste-product'),
        5,
      );

      await store.inventory.reverseWasteLossGroup(original.id);
      expect(
        await store.inventory.totalStockFromSqlite('r17-inv007-waste-product'),
        7,
      );
      expect(
        await _count(
          'stock_movements',
          'reversal_of_movement_id = ? AND deleted_at = ?',
          <Variable<Object>>[
            Variable<String>(original.id),
            const Variable<String>(''),
          ],
        ),
        1,
      );
      expect(
        await _count(
          'journal_entries',
          "reference_type = 'inventory_waste_reversal' AND reference_id = ? "
              "AND status = 'posted' AND deleted_at = ?",
          <Variable<Object>>[
            Variable<String>(groupId),
            const Variable<String>(''),
          ],
        ),
        1,
      );
      expect(
        await _count(
          'sync_events',
          "entity_type = 'stock_movement' AND operation = 'reverse_waste' "
              'AND entity_id = ?',
          <Variable<Object>>[Variable<String>('reversal-${original.id}')],
        ),
        1,
      );
    },
  );
}
