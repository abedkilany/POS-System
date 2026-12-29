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

const MethodChannel _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

Future<List<Map<String, Object?>>> _rows(
  String sql, [
  List<Variable<Object>> variables = const <Variable<Object>>[],
]) async => (await SqliteMigrationManager.database!
        .customSelect(sql, variables: variables)
        .get())
    .map((row) => Map<String, Object?>.of(row.data))
    .toList(growable: false);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('R17-A06-W2 AUX-063 repeated startup preserves the first cutover',
      () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorageChannel, (call) async => null);
    await LocalDatabaseService.resetForTesting();

    AppStore? firstStore;
    AppStore? restartedStore;
    try {
      await SqliteMigrationManager.initializeFreshSqlite();
      await LocalDatabaseService.initialize();
      expect(LocalDatabaseService.isSqliteDatabaseForTesting, isFalse);
      final database = SqliteMigrationManager.database!;
      const storeId = 'r17-aux063-restart-store';
      const branchId = 'main';
      const deviceId = 'r17-aux063-restart-device';
      const at = '2026-08-29T03:00:00.000Z';
      const productId = 'r17-aux063-restart-product';

      await LocalDatabaseService.setString('sync_device_id_v1', deviceId);
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(<String, dynamic>{
          'storeId': storeId,
          'branchId': branchId,
          'deviceId': deviceId,
          'deviceName': 'R17 AUX-063 restart device',
          'platform': 'unknown',
          'deviceRole': 'standalone',
          'appRole': 'store',
          'syncMode': 'localOnly',
          'createdAt': at,
          'updatedAt': at,
          'deviceToken': 'r17-aux063-restart-token',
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
            name: 'R17 AUX-063 restart product',
            code: 'R17-AUX063-RESTART',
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

      firstStore = AppStore();
      await firstStore.runtime.initialize(hydrateHeavyData: false);
      final firstClosure = await database.customSelect(
        "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_closed_at'",
      ).getSingle();
      final firstClosedAt = firstClosure.read<String>('value');
      expect(firstClosedAt, isNotEmpty);
      final batchesAfterFirstStartup = await _rows(
        'SELECT * FROM inventory_batches WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      );
      final balancesAfterFirstStartup = await _rows(
        'SELECT * FROM inventory_batch_balances WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      );
      final cutoversAfterFirstStartup = await _rows(
        'SELECT * FROM unified_batch_cutovers WHERE store_id = ? ORDER BY id',
        const <Variable<Object>>[Variable<String>(storeId)],
      );
      expect(cutoversAfterFirstStartup, hasLength(1));
      expect(balancesAfterFirstStartup, hasLength(1));
      expect((balancesAfterFirstStartup.single['quantity'] as num).toDouble(), 7);

      firstStore.dispose();
      firstStore = null;
      await LocalDatabaseService.resetForTesting();
      final reopen =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(reopen.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.initialize();
      expect(LocalDatabaseService.isSqliteDatabaseForTesting, isFalse);

      restartedStore = AppStore();
      await restartedStore.runtime.initialize(hydrateHeavyData: false);
      final closureAfterRestart = await SqliteMigrationManager.database!
          .customSelect(
        "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_closed_at'",
      ).getSingle();
      expect(closureAfterRestart.read<String>('value'), firstClosedAt);
      expect(
        await _rows(
          'SELECT * FROM inventory_batches WHERE store_id = ? ORDER BY id',
          const <Variable<Object>>[Variable<String>(storeId)],
        ),
        batchesAfterFirstStartup,
      );
      expect(
        await _rows(
          'SELECT * FROM inventory_batch_balances WHERE store_id = ? ORDER BY id',
          const <Variable<Object>>[Variable<String>(storeId)],
        ),
        balancesAfterFirstStartup,
      );
      expect(
        await _rows(
          'SELECT * FROM unified_batch_cutovers WHERE store_id = ? ORDER BY id',
          const <Variable<Object>>[Variable<String>(storeId)],
        ),
        cutoversAfterFirstStartup,
      );
      final costing = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
      ).getSingle();
      expect(costing.read<String>('value'), 'batch');
      final state = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_state'",
      ).getSingle();
      expect(state.read<String>('value'), 'completed');
    } finally {
      firstStore?.dispose();
      restartedStore?.dispose();
      await LocalDatabaseService.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
    }
  });
}
