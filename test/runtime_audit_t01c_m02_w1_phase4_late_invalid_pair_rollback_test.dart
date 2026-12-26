import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/unified_batch_phase4_closure_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/product.dart';

Product _product(String id) => Product(
      id: id,
      name: id,
      code: id.toUpperCase(),
      price: 10,
      cost: 2.5,
      usdCost: 2.5,
      stock: 0,
      category: 'M02 AUX-063',
      trackStock: true,
      storeId: 'store-1',
      branchId: 'main',
      createdAt: DateTime.utc(2026, 8, 29),
      updatedAt: DateTime.utc(2026, 8, 29),
    );

Future<void> _persistProduct(VentioDriftDatabase db, Product product) =>
    BusinessSqliteStore.upsertEntityPayloads(
      db,
      BusinessSqliteStore.productsKey,
      <Map<String, dynamic>>[product.toJson()],
    );

Future<void> _warehouseQuantity(
  VentioDriftDatabase db,
  Product product,
  double quantity,
) =>
    db.customStatement(
      '''
      INSERT INTO warehouse_inventory
        (id, store_id, branch_id, warehouse_id, product_id, quantity,
         created_at, updated_at, device_id, last_modified_by_device_id,
         sync_status, version)
      VALUES (?, 'store-1', 'main', 'main', ?, ?,
              '2026-08-29T00:00:00.000Z', '2026-08-29T00:00:00.000Z',
              'device-1', 'device-1', 'pending', 1)
      ''',
      <Object?>['store-1::main::${product.id}', product.id, quantity],
    );

void main() {
  test(
    'AUD-T01C-M02-W1-AUX-063-I-02 late negative warehouse pair rolls back earlier cutover',
    () async {
      final db = VentioDriftDatabase(NativeDatabase.memory());
      await db.initializeFoundation();
      addTearDown(db.close);

      final validFirst = _product('m02-w1-a-valid-first');
      final invalidLater = _product('m02-w1-z-negative-later');
      await _persistProduct(db, validFirst);
      await _persistProduct(db, invalidLater);
      await _warehouseQuantity(db, validFirst, 7);
      await _warehouseQuantity(db, invalidLater, -2);
      Future<int> rowCount(String sql) async {
        final row = await db.customSelect(sql).getSingle();
        return row.read<int>('row_count');
      }

      final batchBalancesBefore = await rowCount(
        '''SELECT COUNT(*) AS row_count FROM inventory_batch_balances
           WHERE store_id = 'store-1' ''',
      );
      final costingHistoryBefore = await rowCount(
        '''SELECT COUNT(*) AS row_count FROM costing_method_history
           WHERE store_id = 'store-1' AND deleted_at = '' ''',
      );
      final pendingSyncBefore = await rowCount(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      );
      final syncEventsBefore = await rowCount(
        'SELECT COUNT(*) AS row_count FROM sync_events',
      );
      final costingSettingBefore = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
      ).getSingleOrNull();
      final migrationMetaBefore = await db.customSelect(
        '''SELECT key, value FROM migration_meta
           WHERE key IN (
             'unified_batch_phase4_closed_at',
             'unified_batch_phase4_state',
             'unified_batch_phase4_error',
             'unified_batch_legacy_cost_layers_mode'
           ) ORDER BY key''',
      ).get();
      final sourceBefore = await db.customSelect(
        '''SELECT product_id, quantity FROM warehouse_inventory
           WHERE product_id IN (?, ?) ORDER BY product_id''',
        variables: <Variable<Object>>[
          Variable<String>(validFirst.id),
          Variable<String>(invalidLater.id),
        ],
      ).get();
      expect(sourceBefore, hasLength(2));
      expect(sourceBefore.first.read<String>('product_id'), validFirst.id);

      await expectLater(
        UnifiedBatchPhase4ClosureService(db).close(
          storeId: 'store-1',
          branchId: 'main',
          deviceId: 'device-1',
          allowNegativeStock: false,
          closedAt: DateTime.utc(2026, 8, 29, 1),
        ),
        throwsA(isA<StateError>()),
      );

      final sourceAfter = await db.customSelect(
        '''SELECT product_id, quantity FROM warehouse_inventory
           WHERE product_id IN (?, ?) ORDER BY product_id''',
        variables: <Variable<Object>>[
          Variable<String>(validFirst.id),
          Variable<String>(invalidLater.id),
        ],
      ).get();
      expect(sourceAfter, hasLength(2));
      expect(sourceAfter[0].read<String>('product_id'), validFirst.id);
      expect(sourceAfter[0].read<double>('quantity'), 7);
      expect(sourceAfter[1].read<String>('product_id'), invalidLater.id);
      expect(sourceAfter[1].read<double>('quantity'), -2);
      final cutovers = await db.customSelect(
        '''SELECT product_id FROM unified_batch_cutovers
           WHERE store_id = ? AND product_id IN (?, ?)''',
        variables: <Variable<Object>>[
          const Variable<String>('store-1'),
          Variable<String>(validFirst.id),
          Variable<String>(invalidLater.id),
        ],
      ).get();
      expect(cutovers, isEmpty);
      final createdBatches = await db.customSelect(
        '''SELECT id FROM inventory_batches
           WHERE store_id = ? AND product_id IN (?, ?)''',
        variables: <Variable<Object>>[
          const Variable<String>('store-1'),
          Variable<String>(validFirst.id),
          Variable<String>(invalidLater.id),
        ],
      ).get();
      expect(createdBatches, isEmpty);
      final batchBalancesAfter = await rowCount(
        '''SELECT COUNT(*) AS row_count FROM inventory_batch_balances
           WHERE store_id = 'store-1' ''',
      );
      expect(batchBalancesAfter, batchBalancesBefore);
      final costingHistoryAfter = await rowCount(
        '''SELECT COUNT(*) AS row_count FROM costing_method_history
           WHERE store_id = 'store-1' AND deleted_at = '' ''',
      );
      expect(costingHistoryAfter, costingHistoryBefore);
      final costingSettingAfter = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
      ).getSingleOrNull();
      expect(
        costingSettingAfter?.read<String>('value'),
        costingSettingBefore?.read<String>('value'),
      );
      final pendingSyncAfter = await rowCount(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      );
      expect(pendingSyncAfter, pendingSyncBefore);
      final syncEventsAfter = await rowCount(
        'SELECT COUNT(*) AS row_count FROM sync_events',
      );
      expect(syncEventsAfter, syncEventsBefore);
      final migrationMetaAfter = await db.customSelect(
        '''SELECT key, value FROM migration_meta
           WHERE key IN (
             'unified_batch_phase4_closed_at',
             'unified_batch_phase4_state',
             'unified_batch_phase4_error',
             'unified_batch_legacy_cost_layers_mode'
           ) ORDER BY key''',
      ).get();
      expect(
        migrationMetaAfter
            .map((row) => <String?>[
                  row.read<String>('key'),
                  row.read<String>('value'),
                ])
            .toList(),
        migrationMetaBefore
            .map((row) => <String?>[
                  row.read<String>('key'),
                  row.read<String>('value'),
                ])
            .toList(),
      );
      final closureMarker = await db.customSelect(
        "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_closed_at'",
      ).getSingleOrNull();
      expect(closureMarker, isNull);
    },
  );
}
