import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

void main() {
  tearDown(() async {
    await LocalDatabaseService.resetForTesting();
  });

  test(
    'AUD-T01C-M02-W1-AUX-072-N-01 native startup backfill persists inventory and retires legacy stock',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      const secureStorageChannel =
          MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      final secureStorage = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secureStorageChannel, (call) async {
        switch (call.method) {
          case 'read':
            return secureStorage[call.arguments['key'] as String];
          case 'write':
            secureStorage[call.arguments['key'] as String] =
                call.arguments['value'] as String? ?? '';
            return null;
          case 'delete':
            secureStorage.remove(call.arguments['key'] as String);
            return null;
          case 'containsKey':
            return secureStorage.containsKey(call.arguments['key'] as String);
          case 'readAll':
            return secureStorage;
          case 'deleteAll':
            secureStorage.clear();
            return null;
          default:
            return null;
        }
      });

      await LocalDatabaseService.resetForTesting();
      final legacyDatabase = VentioDriftDatabase();
      await legacyDatabase.initializeFoundation();
      final product = Product(
        id: 'audit-startup-backfill',
        name: 'Audit Startup Backfill',
        code: 'AUD-STARTUP-BACKFILL',
        price: 10,
        cost: 4,
        stock: 9,
        category: 'Audit',
        trackStock: true,
        storeId: 'audit-startup-store',
        branchId: 'main',
        deviceId: 'audit-startup-device',
      );
      final identity = AppIdentity(
        storeId: 'audit-startup-store',
        branchId: 'main',
        deviceId: 'audit-startup-device',
        deviceName: 'Audit Startup Device',
        platform: AppPlatformType.unknown,
        deviceRole: DeviceRole.standalone,
        appRole: AppRole.store,
        syncMode: SyncMode.localOnly,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      await legacyDatabase.customInsert(
        'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
        variables: <Variable<Object>>[
          Variable<String>('app_identity_v1'),
          Variable<String>(jsonEncode(identity.toJson())),
          Variable<String>('2026-01-01T00:00:00.000Z'),
        ],
      );
      await BusinessSqliteStore.upsertEntityPayloads(
        legacyDatabase,
        BusinessSqliteStore.productsKey,
        <Map<String, dynamic>>[product.toJson()],
      );
      await BusinessSqliteStore.markFreshInstallValidated(legacyDatabase);
      await SyncSqliteStore.markSyncMigrationCompleted(legacyDatabase);
      await legacyDatabase.close();

      final store = AppStore();
      try {
        await store.runtime.initialize();
        await store.runtime.ensureHeavyDataLoaded(failOnError: true);
        final database = SqliteMigrationManager.database!;
        final columns = await database.customSelect(
          'PRAGMA table_info(products)',
        ).get();
        expect(
          columns.any((row) => row.data['name'] == 'stock'),
          isFalse,
        );

        final persisted = await database.customSelect(
          'SELECT id, store_id, warehouse_id, product_id, quantity '
          'FROM warehouse_inventory WHERE product_id = ?',
          variables: <Variable<Object>>[
            Variable<String>(product.id),
          ],
        ).get();
        expect(persisted, hasLength(1));
        expect(persisted.single.data['store_id'], product.storeId);
        expect(persisted.single.data['warehouse_id'], 'main');
        expect(persisted.single.data['quantity'], 9);
        expect(
          await store.inventory.warehouseStockFromSqlite(
            product.id,
            warehouseId: 'main',
          ),
          9,
        );
        expect(await store.inventory.totalStockFromSqlite(product.id), 9);
      } finally {
        await store.runtime.prepareForShutdown();
        store.dispose();
      }
    },
  );
}
