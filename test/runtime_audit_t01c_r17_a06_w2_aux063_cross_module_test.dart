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

  test('R17-A06-W2 AUX-063 startup cutover is consumed by inventory posting',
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
      const storeId = 'r17-aux063-store';
      const branchId = 'main';
      const deviceId = 'r17-aux063-device';
      const at = '2026-08-29T01:00:00.000Z';

      await LocalDatabaseService.setString('sync_device_id_v1', deviceId);
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(<String, dynamic>{
          'storeId': storeId,
          'branchId': branchId,
          'deviceId': deviceId,
          'deviceName': 'R17 AUX-063 test device',
          'platform': 'unknown',
          'deviceRole': 'standalone',
          'appRole': 'store',
          'syncMode': 'localOnly',
          'createdAt': at,
          'updatedAt': at,
          'deviceToken': 'r17-aux063-token',
          'storeEpoch': 1,
          'recoveryKey': 'ABCD-EFGH-IJKL-MNOP',
          'activeSyncTransport': 'local',
        }),
      );
      await database.customStatement(
        'INSERT OR REPLACE INTO migration_meta (key, value, updated_at) '
        'VALUES (?, ?, ?)',
        <Object?>['unified_batch_phase4_closed_at', at, at],
      );

      const productId = 'r17-aux063-product';
      await BusinessSqliteStore.upsertEntityPayloads(
        database,
        BusinessSqliteStore.productsKey,
        <Map<String, dynamic>>[
          Product(
            id: productId,
            name: 'R17 AUX-063 product',
            code: 'R17-AUX063',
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

      store = AppStore();
      await store.runtime.initialize(hydrateHeavyData: false);
      await store.runtime.ensureHeavyDataLoaded(failOnError: true);
      final owner = store.security.users.first;
      await store.security.applySessionUser(
        activeUser: owner,
        currentRole: owner.roleId,
        permissions: {AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );

      final initialBatchBalance = await database.customSelect(
        '''
          SELECT quantity FROM inventory_batch_balances
          WHERE store_id = ? AND warehouse_id = 'main' AND product_id = ?
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(storeId),
          Variable<String>(productId),
        ],
      ).getSingle();
      expect((initialBatchBalance.read<num>('quantity')).toDouble(), 7);
      final costingLock = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
      ).getSingle();
      expect(costingLock.read<String>('value'), 'batch');

      // The public inventory receiver posts through InventoryPostingService,
      // which consumes the completed Phase 4 state and batch balance.
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: 'main',
        quantityDelta: 2,
        reason: 'R17 cross-module cutover witness',
        adjustmentCategory: 'opening',
        operationReferenceId: 'r17-aux063-cross-module-adjustment',
      );

      expect(await store.inventory.totalStockFromSqlite(productId), 9);
      final receiverBatchBalance = await database.customSelect(
        '''
          SELECT quantity FROM inventory_batch_balances
          WHERE store_id = ? AND warehouse_id = 'main' AND product_id = ?
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(storeId),
          Variable<String>(productId),
        ],
      ).getSingle();
      expect((receiverBatchBalance.read<num>('quantity')).toDouble(), 9);
      final receiverMovement = await database.customSelect(
        '''
          SELECT movement_type, quantity, batch_id
          FROM stock_movements WHERE movement_group_id = ? AND deleted_at = ''
        ''',
        variables: const <Variable<Object>>[
          Variable<String>('r17-aux063-cross-module-adjustment'),
        ],
      ).getSingle();
      expect((receiverMovement.read<num>('quantity')).toDouble(), 2);
      expect(receiverMovement.read<String>('batch_id'), isNotEmpty);
    } finally {
      store?.dispose();
      await LocalDatabaseService.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
    }
  });
}
