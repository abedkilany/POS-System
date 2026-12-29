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

import 'phase5_manufacturing_transfer_test.dart' as support;

const MethodChannel _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('R17-A06-W2 AUX-063 authorized same-company receiver reads cutover state',
      () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorageChannel, (call) async => null);
    await LocalDatabaseService.resetForTesting();

    AppStore? host;
    AppStore? receiver;
    try {
      await SqliteMigrationManager.initializeFreshSqlite();
      await LocalDatabaseService.initialize();
      expect(LocalDatabaseService.isSqliteDatabaseForTesting, isFalse);
      final hostDb = SqliteMigrationManager.database!;
      const storeId = 'r17-aux063-sync-store';
      const branchId = 'main';
      const deviceId = 'r17-aux063-sync-host';
      const at = '2026-08-29T05:00:00.000Z';
      const productId = 'r17-aux063-sync-product';
      await LocalDatabaseService.setString('sync_device_id_v1', deviceId);
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(<String, dynamic>{
          'storeId': storeId,
          'branchId': branchId,
          'deviceId': deviceId,
          'deviceName': 'R17 AUX-063 sync host',
          'platform': 'unknown',
          'deviceRole': 'standalone',
          'appRole': 'store',
          'syncMode': 'localOnly',
          'createdAt': at,
          'updatedAt': at,
          'deviceToken': 'r17-aux063-sync-token',
          'storeEpoch': 1,
          'recoveryKey': 'ABCD-EFGH-IJKL-MNOP',
          'activeSyncTransport': 'local',
        }),
      );
      await BusinessSqliteStore.upsertEntityPayloads(
        hostDb,
        BusinessSqliteStore.productsKey,
        <Map<String, dynamic>>[
          Product(
            id: productId,
            name: 'R17 AUX-063 sync product',
            code: 'R17-AUX063-SYNC',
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
      await hostDb.customStatement(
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

      host = AppStore();
      await host.runtime.initialize(hydrateHeavyData: false);
      final hostIdentity = host.runtime.identity;
      final chunks =
          await host.sync.exportSnapshotChunks(kind: 'full_store');
      final payload = host.sync.snapshotPayloadFromChunks(chunks);
      expect(payload['inventoryBatches'], isNotEmpty);
      expect(payload['inventoryBatchBalances'], isNotEmpty);
      expect(payload['costingMethodHistory'], isNotEmpty);
      expect(payload['inventoryCostingMethod'], <String>['batch']);
      final snapshotJson = jsonEncode(<String, Object?>{
        'snapshotChunks': chunks,
      });

      host.dispose();
      host = null;
      await LocalDatabaseService.resetForTesting();
      receiver = await support.readyPhase5SqliteStore();
      await receiver.security.recoverOnlineStoreOwnerIdentity(
        storeId: storeId,
        branchId: branchId,
        storeName: 'R17 AUX-063 sync receiver',
        username: 'owner',
        password: 'OwnerPass123',
        hostDeviceId: hostIdentity.deviceId,
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      expect(receiver.runtime.identity.isClient, isTrue);
      expect(receiver.runtime.identity.storeId, storeId);

      // This is the app's supported snapshot receive/import boundary. Read the
      // receiving SQLite state independently after the receiver returns.
      await receiver.sync.importSnapshotJson(snapshotJson);
      final receiverDb = SqliteMigrationManager.database!;
      final batch = await receiverDb.customSelect(
        'SELECT id, product_id, unit_cost FROM inventory_batches '
        'WHERE store_id = ? AND product_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(storeId),
          Variable<String>(productId),
        ],
      ).getSingle();
      final exportedBatch = (payload['inventoryBatches'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .singleWhere((row) => row['productId'] == productId);
      expect(batch.read<String>('id'), exportedBatch['id']);
      expect(batch.read<String>('product_id'), productId);
      final balance = await receiverDb.customSelect(
        '''
          SELECT quantity FROM inventory_batch_balances
          WHERE store_id = ? AND warehouse_id = 'main' AND product_id = ?
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(storeId),
          Variable<String>(productId),
        ],
      ).getSingle();
      expect((balance.read<num>('quantity')).toDouble(), 7);
      final costing = await receiverDb.customSelect(
        "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
      ).getSingle();
      expect(costing.read<String>('value'), 'batch');
      final receiverHistory = await receiverDb.customSelect(
        'SELECT method FROM costing_method_history WHERE store_id = ? '
        'ORDER BY effective_from, id',
        variables: const <Variable<Object>>[Variable<String>(storeId)],
      ).get();
      expect(receiverHistory, isNotEmpty);
      expect(receiverHistory.any((row) => row.read<String>('method') == 'batch'),
          isTrue);
    } finally {
      host?.dispose();
      receiver?.dispose();
      await LocalDatabaseService.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
    }
  });
}
