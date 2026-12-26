import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/core/services/unified_batch_phase4_closure_service.dart';
import 'package:ventio/features/maintenance/product_cost_repair_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product_costing.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/stock_movement.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/warehouse.dart';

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
    'AUD-T01C-M02-W3-INV-009-FA-01 failed expiry journal insert rolls batch effects back',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'w3-inv009-failure-product',
          code: 'W3-INV009-FA',
          stock: 0,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'W3 INV009 failure warehouse',
        code: 'W3-I9F',
      );
      await store.inventory.adjustStock(
        productId: 'w3-inv009-failure-product',
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'INV009 failure rollback opening quantity',
        operationReferenceId: 'AUD-T01C-W3-INV009-FA-OPEN',
      );
      final batchRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM inventory_batches "
        "WHERE source_id = 'AUD-T01C-W3-INV009-FA-OPEN' AND deleted_at = ''",
      ).getSingle();
      final batchId = batchRow.read<String>('id');
      final db = SqliteMigrationManager.database!;
      final balanceBefore = await db.customSelect(
        'SELECT quantity FROM inventory_batch_balances '
        'WHERE batch_id = ? AND warehouse_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(batchId),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      expect(balanceBefore.read<double>('quantity'), 5);

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w3-inv009-failure-manager',
          fullName: 'W3 INV009 Failure Manager',
          username: 'w3-inv009-failure-manager',
          passwordHash: '',
          roleId: 'w3-inv009-failure-manager-role',
          extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
        ),
        currentRole: 'w3-inv009-failure-manager-role',
        permissions: const <String>{AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );

      Future<Map<String, List<Map<String, dynamic>>>> snapshot() async {
        final result = <String, List<Map<String, dynamic>>>{};
        for (final table in <String>[
          'inventory_batches', 'inventory_batch_balances',
          'warehouse_inventory', 'inventory_stock_deficits',
          'inventory_deficit_settlements', 'unified_batch_cutovers',
          'products', 'stock_movements', 'stock_operations',
          'journal_entries', 'journal_lines', 'account_transactions',
          'pending_sync_changes', 'sync_events', 'sync_queue',
        ]) {
          final rows = await db.customSelect('SELECT * FROM $table').get();
          final values = rows.map((r) => r.data).toList()
            ..sort((a, b) => a.toString().compareTo(b.toString()));
          result[table] = values;
        }
        return result;
      }

      final durableBefore = await snapshot();
      final cacheBefore = store.catalog.stockTrackedProducts
          .singleWhere((p) => p.id == 'w3-inv009-failure-product').stock;
      expect(cacheBefore, 5);
      await db.customStatement('''
        CREATE TEMP TRIGGER w3_abort_expiry_adjustment_journal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'inventory_waste'
          AND NEW.reference_no = 'W3-INV009-FA'
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 expiry adjustment journal failure');
        END
      ''');
      try {
        await expectLater(
          store.inventory.adjustExpiryBatchStock(
            productId: 'w3-inv009-failure-product',
            warehouseId: warehouse.id,
            batchId: batchId,
            quantityDelta: -1,
            reason: 'dispose one expired unit under injected journal failure',
            adjustmentCategory: 'expired',
          ),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected W3 expiry adjustment journal failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w3_abort_expiry_adjustment_journal',
        );
      }

      expect(await snapshot(), durableBefore);
      expect(store.catalog.stockTrackedProducts
          .singleWhere((p) => p.id == 'w3-inv009-failure-product').stock,
          cacheBefore);

      // The transaction abort is injected after the batch balance update is
      // staged and before journal/movement commit. Verify its full preimage
      // independently from SQLite and the AppStore projection.
      final balanceAfter = await db.customSelect(
        'SELECT quantity FROM inventory_batch_balances '
        'WHERE batch_id = ? AND warehouse_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(batchId),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      expect(balanceAfter.read<double>('quantity'), 5);
      expect(
        await store.inventory.totalStockFromSqlite('w3-inv009-failure-product'),
        5,
      );
      expect(
        await _count(
          'stock_movements',
          "batch_id = ? AND movement_type = 'inventory_loss' AND deleted_at = ''",
          <Variable<Object>>[Variable<String>(batchId)],
        ),
        0,
      );
      expect(
        await _count(
          'journal_entries',
          "reference_type = 'inventory_waste' AND reference_no = ? "
              "AND deleted_at = ''",
          const <Variable<Object>>[Variable<String>('W3-INV009-FA')],
        ),
        0,
      );
      expect(
        await _count(
          'pending_sync_changes',
          "entity_type = 'stock_movement' AND operation = 'adjust_batch' "
              "AND payload_json LIKE ?",
          const <Variable<Object>>[
            Variable<String>('%w3-inv009-failure-product%'),
          ],
        ),
        0,
      );
      expect(
        await _count(
          'sync_events',
          "entity_type = 'stock_movement' AND operation = 'adjust_batch' "
              "AND payload_json LIKE ?",
          const <Variable<Object>>[
            Variable<String>('%w3-inv009-failure-product%'),
          ],
        ),
        0,
      );
      expect(
        store.inventory.stockMovements.where(
          (movement) =>
              movement.batchId == batchId && movement.type == 'inventory_loss',
        ),
        isEmpty,
      );
    },
  );
}
