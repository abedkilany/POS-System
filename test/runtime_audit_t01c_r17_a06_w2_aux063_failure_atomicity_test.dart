import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

const MethodChannel _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('R17-A06-W2 AUX-063 late closure failure rolls back cutover state',
      () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorageChannel, (call) async => null);
    await LocalDatabaseService.resetForTesting();

    AppStore? store;
    try {
      await SqliteMigrationManager.initializeFreshSqlite();
      await LocalDatabaseService.initialize();
      expect(LocalDatabaseService.isSqliteAuthoritative, isTrue);
      expect(LocalDatabaseService.isSqliteDatabaseForTesting, isFalse);
      final database = SqliteMigrationManager.database!;
      const storeId = 'r17-aux063-failure-store';
      const branchId = 'main';
      const deviceId = 'r17-aux063-failure-device';
      const at = '2026-08-29T02:00:00.000Z';
      const productId = 'r17-aux063-failure-product';

      await LocalDatabaseService.setString('sync_device_id_v1', deviceId);
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(<String, dynamic>{
          'storeId': storeId,
          'branchId': branchId,
          'deviceId': deviceId,
          'deviceName': 'R17 AUX-063 failure device',
          'platform': 'unknown',
          'deviceRole': 'standalone',
          'appRole': 'store',
          'syncMode': 'localOnly',
          'createdAt': at,
          'updatedAt': at,
          'deviceToken': 'r17-aux063-failure-token',
          'storeEpoch': 1,
          'recoveryKey': 'ABCD-EFGH-IJKL-MNOP',
          'activeSyncTransport': 'local',
        }),
      );
      await LocalDatabaseService.setString(
        'inventory_costing_method_v1',
        'weighted_average',
      );
      await BusinessSqliteStore.upsertEntityPayloads(
        database,
        BusinessSqliteStore.productsKey,
        <Map<String, dynamic>>[
          Product(
            id: productId,
            name: 'R17 AUX-063 failure product',
            code: 'R17-AUX063-FAIL',
            price: 10,
            cost: 2.5,
            stock: 0,
            category: 'AUX-063',
            trackStock: true,
            storeId: storeId,
            branchId: branchId,
            deviceId: deviceId,
          ).toJson(),
        ],
      );
      await database.customStatement(
        '''
          INSERT INTO warehouse_inventory
            (id, store_id, branch_id, warehouse_id, product_id, quantity,
             created_at, updated_at, device_id, last_modified_by_device_id,
             sync_status, version)
          VALUES (?, ?, ?, 'main', ?, 7, ?, ?, ?, ?, 'pending', 1)
        ''',
        <Object?>[
          '$storeId::main::$productId',
          storeId,
          branchId,
          productId,
          at,
          at,
          deviceId,
          deviceId,
        ],
      );

      Future<List<Map<String, Object?>>> readRows(
        String sql, [
        List<Variable<Object>> variables = const <Variable<Object>>[],
      ]) async => (await database.customSelect(sql, variables: variables).get())
          .map((row) => Map<String, Object?>.of(row.data))
          .toList(growable: false);

      final warehouseBefore = await readRows(
        'SELECT * FROM warehouse_inventory WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      );
      final batchesBefore = await readRows(
        'SELECT * FROM inventory_batches WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      );
      final balancesBefore = await readRows(
        'SELECT * FROM inventory_batch_balances WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      );
      final cutoversBefore = await readRows(
        'SELECT * FROM unified_batch_cutovers WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      );
      final costingHistoryBefore = await readRows(
        'SELECT * FROM costing_method_history ORDER BY id',
      );

      await database.customStatement('''
        CREATE TRIGGER r17_aux063_reject_phase4_costing_history
        BEFORE INSERT ON costing_method_history
        WHEN NEW.reason = 'Unified Batch Phase 4 production cutover'
        BEGIN
          SELECT RAISE(ABORT, 'injected late Phase 4 costing-history failure');
        END
      ''');
      store = AppStore();
      await store.runtime.initialize(hydrateHeavyData: false);
      await database.customStatement(
        'DROP TRIGGER IF EXISTS r17_aux063_reject_phase4_costing_history',
      );

      expect(await readRows(
        'SELECT * FROM warehouse_inventory WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      ), warehouseBefore);
      expect(await readRows(
        'SELECT * FROM inventory_batches WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      ), batchesBefore);
      expect(await readRows(
        'SELECT * FROM inventory_batch_balances WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      ), balancesBefore);
      expect(await readRows(
        'SELECT * FROM unified_batch_cutovers WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      ), cutoversBefore);
      expect(await readRows(
        'SELECT * FROM costing_method_history ORDER BY id',
      ), costingHistoryBefore);
      final costingSetting = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
      ).getSingle();
      expect(costingSetting.read<String>('value'), 'weighted_average');
      final closureMeta = await readRows(
        '''
          SELECT key, value FROM migration_meta
          WHERE key IN ('unified_batch_phase4_closed_at',
                        'unified_batch_legacy_cost_layers_mode')
          ORDER BY key
        ''',
      );
      expect(closureMeta, isEmpty);
      final state = await database.customSelect(
        "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_state'",
      ).getSingle();
      expect(state.read<String>('value'), 'blocked');

      await store.runtime.ensureHeavyDataLoaded(failOnError: true);
      final owner = store.security.users.first;
      await store.security.applySessionUser(
        activeUser: owner,
        currentRole: owner.roleId,
        permissions: {AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );
      await expectLater(
        store.inventory.adjustStock(
          productId: productId,
          warehouseId: 'main',
          quantityDelta: 1,
          reason: 'must remain blocked after failed cutover',
          adjustmentCategory: 'opening',
          operationReferenceId: 'r17-aux063-blocked-adjustment',
        ),
        throwsA(anything),
      );
      expect(await readRows(
        'SELECT * FROM warehouse_inventory WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      ), warehouseBefore);
      expect(await readRows(
        'SELECT * FROM inventory_batches WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      ), batchesBefore);
      expect(await readRows(
        'SELECT * FROM inventory_batch_balances WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      ), balancesBefore);
      expect(await readRows(
        'SELECT * FROM unified_batch_cutovers WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      ), cutoversBefore);
    } finally {
      store?.dispose();
      await LocalDatabaseService.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
    }
  });
}
