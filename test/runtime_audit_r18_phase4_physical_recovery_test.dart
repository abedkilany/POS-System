import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/unified_batch_phase4_closure_service.dart';
import 'package:ventio/core/storage/sqlite/physical_recovery_archive.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as raw;
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_database_connection.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product.dart';

const MethodChannel _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUX-063 startup cutover recovers the exact linked physical preimage in isolation',
      () async {
    expect(Platform.environment['FLUTTER_TEST'], 'true');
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
      const storeId = 'r12-aux063-store';
      const branchId = 'main';
      const deviceId = 'r12-aux063-device';
      const closedAt = '2026-08-29T01:00:00.000Z';

      await LocalDatabaseService.setString(
        'sync_device_id_v1',
        deviceId,
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(<String, dynamic>{
          'storeId': storeId,
          'branchId': branchId,
          'deviceId': deviceId,
          'deviceName': 'AUX-063 test device',
          'platform': 'unknown',
          'deviceRole': 'standalone',
          'appRole': 'store',
          'syncMode': 'localOnly',
          'createdAt': closedAt,
          'updatedAt': closedAt,
          'deviceToken': 'r12-aux063-token',
          'storeEpoch': 1,
          'recoveryKey': 'ABCD-EFGH-IJKL-MNOP',
          'activeSyncTransport': 'local',
        }),
      );

      final product = Product(
        id: 'r12-aux063-product',
        name: 'AUX-063 product',
        code: 'R12-AUX063',
        price: 10,
        cost: 2.5,
        stock: 0,
        category: 'AUX-063',
        trackStock: true,
        storeId: storeId,
        branchId: branchId,
        deviceId: deviceId,
      );
      await BusinessSqliteStore.upsertEntityPayloads(
        database,
        BusinessSqliteStore.productsKey,
        <Map<String, dynamic>>[product.toJson()],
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
          '$storeId::main::${product.id}',
          storeId,
          branchId,
          product.id,
          closedAt,
          closedAt,
          deviceId,
          deviceId,
        ],
      );

      await LocalDatabaseService.setString('inventory_costing_method_v1', 'fifo');
      store = AppStore();
      await store.runtime.initialize(hydrateHeavyData: false);
      expect(store.runtime.identity.storeId, storeId);

      final path = await getVentioSqliteDirectoryPath();
      final observer = VentioDriftDatabase(
        NativeDatabase(File('$path${Platform.pathSeparator}ventio.sqlite')),
      );
      try {
        final batchBalance = await observer.customSelect(
          "SELECT quantity FROM inventory_batch_balances "
          "WHERE store_id = ? AND warehouse_id = 'main' AND product_id = ?",
          variables: <Variable<Object>>[
            const Variable<String>(storeId),
            const Variable<String>('r12-aux063-product'),
          ],
        ).getSingle();
        expect((batchBalance.read<num>('quantity')).toDouble(), 7);

        final costingLock = await observer.customSelect(
          "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
        ).getSingle();
        expect(costingLock.read<String>('value'), 'batch');

        final closureTime = await observer.customSelect(
          "SELECT value FROM migration_meta "
          "WHERE key = 'unified_batch_phase4_closed_at'",
        ).getSingle();
        expect(DateTime.tryParse(closureTime.read<String>('value')), isNotNull);

        final vault = Directory(p.join(path, 'migration-recovery'));
        Directory? checkpoint;
        for (final item in await vault.list().toList()) {
          if (item is! Directory) continue;
          final receipt = await PhysicalRecoveryArchive.verify(item);
          if (receipt['operation'] == 'unified-batch-phase4-before-close' &&
              (receipt['context'] as Map)['storeId'] == storeId) {
            checkpoint = item;
          }
        }
        expect(checkpoint, isNotNull);
        final receipt = await PhysicalRecoveryArchive.verify(checkpoint!);
        final link = await observer.customSelect(
            "SELECT value FROM migration_meta WHERE key='unified_batch_phase4_recovery_checkpoint_v1'").getSingle();
        expect(link.read<String>('value'), receipt['captureId']);
        expect(await UnifiedBatchPhase4ClosureService(observer).needsRecoveryCheckpoint(storeId), isFalse);
        final separateCopy = await PhysicalRecoveryArchive.restoreForInspection(
            checkpoint: checkpoint!, outputRoot: Directory(p.join(path, 'recovered')));
        final isolated = raw.sqlite3.open(separateCopy.path, mode: raw.OpenMode.readOnly);
        try {
          expect(isolated.select("SELECT quantity FROM warehouse_inventory WHERE id=?",
              ['$storeId::main::${product.id}']).single['quantity'], 7);
          expect(isolated.select('SELECT * FROM unified_batch_cutovers WHERE store_id=?', [storeId]), isEmpty);
          expect(isolated.select("SELECT value FROM migration_meta WHERE key='unified_batch_phase4_closed_at'"), isEmpty);
          expect(isolated.select("SELECT value FROM settings WHERE key='inventory_costing_method_v1'").single['value'], 'fifo');
        } finally {
          isolated.dispose();
        }
        expect((await observer.customSelect(
            "SELECT COUNT(*) AS n FROM unified_batch_cutovers WHERE store_id = ?",
            variables: [const Variable<String>(storeId)]).getSingle()).read<int>('n'), greaterThan(0));
      } finally {
        await observer.close();
      }
    } finally {
      store?.dispose();
      await LocalDatabaseService.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
    }
  });
}
