import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_database_connection_io.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

const MethodChannel _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('R17-A06-W2 AUX-063 startup persists cutover to native SQLite file',
      () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorageChannel, (call) async => null);
    await LocalDatabaseService.resetForTesting();

    AppStore? store;
    VentioDriftDatabase? observer;
    try {
      await SqliteMigrationManager.initializeFreshSqlite();
      await LocalDatabaseService.initialize();
      expect(LocalDatabaseService.isSqliteAuthoritative, isTrue);
      expect(LocalDatabaseService.isSqliteDatabaseForTesting, isFalse);
      final database = SqliteMigrationManager.database!;
      const storeId = 'r17-aux063-physical-store';
      const branchId = 'main';
      const deviceId = 'r17-aux063-physical-device';
      const at = '2026-08-29T04:00:00.000Z';
      const productId = 'r17-aux063-physical-product';

      await LocalDatabaseService.setString('sync_device_id_v1', deviceId);
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(<String, dynamic>{
          'storeId': storeId,
          'branchId': branchId,
          'deviceId': deviceId,
          'deviceName': 'R17 AUX-063 physical device',
          'platform': 'unknown',
          'deviceRole': 'standalone',
          'appRole': 'store',
          'syncMode': 'localOnly',
          'createdAt': at,
          'updatedAt': at,
          'deviceToken': 'r17-aux063-physical-token',
          'storeEpoch': 1,
          'recoveryKey': 'ABCD-EFGH-IJKL-MNOP',
          'activeSyncTransport': 'local',
        }),
      );
      await BusinessSqliteStore.upsertEntityPayloads(
        database,
        BusinessSqliteStore.productsKey,
        <Map<String, dynamic>>[
          Product(
            id: productId,
            name: 'R17 AUX-063 physical product',
            code: 'R17-AUX063-PHYS',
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

      final path = await getVentioSqliteDirectoryPath();
      final sqliteFile = File('$path${Platform.pathSeparator}ventio.sqlite');
      expect(await sqliteFile.exists(), isTrue);
      expect(await sqliteFile.length(), greaterThan(0));

      // A second Drift connection reads committed bytes from the same native
      // SQLite file, independent of the AppStore and migration connection.
      observer = VentioDriftDatabase(
        NativeDatabase.createInBackground(sqliteFile),
      );
      await observer.initializeFoundation();
      final closure = await observer.customSelect(
        "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_closed_at'",
      ).getSingle();
      expect(closure.read<String>('value'), isNotEmpty);
      final batchBalance = await observer.customSelect(
        '''
          SELECT quantity FROM inventory_batch_balances
          WHERE store_id = ? AND warehouse_id = 'main' AND product_id = ?
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(storeId),
          Variable<String>(productId),
        ],
      ).getSingle();
      expect((batchBalance.read<num>('quantity')).toDouble(), 7);
      final costing = await observer.customSelect(
        "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
      ).getSingle();
      expect(costing.read<String>('value'), 'batch');
      final cutoverCount = await observer.customSelect(
        'SELECT COUNT(*) AS count FROM unified_batch_cutovers WHERE store_id = ?',
        variables: const <Variable<Object>>[Variable<String>(storeId)],
      ).getSingle();
      expect(cutoverCount.read<int>('count'), 1);
    } finally {
      await observer?.close();
      store?.dispose();
      await LocalDatabaseService.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
    }
  });
}
