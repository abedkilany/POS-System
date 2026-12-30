import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product.dart';

const _productId = 'r17-a05-w3-aux004-restart-product';
const _pendingProductId = 'r17-a05-w3-aux004-restart-pending-product';

Future<Map<String, Object?>> _productRow(VentioDriftDatabase db) async {
  final rows = await db.customSelect(
    'SELECT id, deleted_at FROM products WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(_productId)],
  ).get();
  return rows.single.data;
}

Future<void> _closeStore(AppStore? store) async {
  if (store != null) {
    await store.runtime.prepareForShutdown();
    store.dispose();
  }
  await LocalDatabaseService.resetForTesting();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A05-W3-03 AUX-004 cleanup does not persist across SQLite restart',
    () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      await LocalDatabaseService.resetForTesting();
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

      final directory =
          await Directory.systemTemp.createTemp('r17_a05_w3_aux004_restart_');
      final file = File('${directory.path}/store.sqlite');
      AppStore? activeStore;
      addTearDown(() async {
        await _closeStore(activeStore);
        if (await directory.exists()) await directory.delete(recursive: true);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(secureStorageChannel, null);
      });

      final firstDb = VentioDriftDatabase(NativeDatabase(file));
      await firstDb.initializeFoundation();
      await BusinessSqliteStore.markFreshInstallValidated(firstDb);
      await SyncSqliteStore.markSyncMigrationCompleted(firstDb);
      final deletedAt = DateTime.utc(2020, 1, 2).toIso8601String();
      final product = Product(
        id: _productId,
        code: 'R17-A05-W3-RESTART',
        name: 'R17 cleanup restart fixture',
        price: 4,
        cost: 2,
        stock: 0,
        category: 'Audit',
        deletedAt: DateTime.parse(deletedAt),
      );
      await BusinessSqliteStore.upsertEntityPayloads(
        firstDb,
        BusinessSqliteStore.productsKey,
        <Map<String, dynamic>>[product.toJson()],
        sortIndices: const <int?>[0],
      );
      await LocalDatabaseService.useSqliteDatabaseForTesting(firstDb);
      await LocalDatabaseService.initialize();
      activeStore = AppStore();
      await activeStore!.runtime.initialize(hydrateHeavyData: false);
      await activeStore!.runtime.ensureHeavyDataLoaded(failOnError: true);

      await activeStore!.catalog.addOrUpdateProduct(
        Product(
          id: _pendingProductId,
          code: 'R17-A05-W3-RESTART-PENDING',
          name: 'Pending tombstone after reopen',
          price: 4,
          cost: 2,
          stock: 0,
          category: 'Audit',
        ),
      );
      await activeStore!.catalog.deleteProduct(_pendingProductId);

      final beforeCleanup = await _productRow(firstDb);
      expect(beforeCleanup['deleted_at'], deletedAt);
      final removed = await activeStore!.sync.cleanupSoftDeletedRecords(
        retention: Duration.zero,
      );
      expect(removed, 1);
      expect(
        activeStore!.catalog.products.any((item) => item.id == _productId),
        isFalse,
      );
      expect(
        await firstDb.customSelect(
          'SELECT COUNT(*) AS c FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(_productId)],
        ).getSingle().then((row) => row.read<int>('c')),
        0,
      );
      expect(
        await firstDb.customSelect(
          'SELECT COUNT(*) AS c FROM products WHERE id = ?',
          variables: <Variable<Object>>[
            Variable<String>(_pendingProductId),
          ],
        ).getSingle().then((row) => row.read<int>('c')),
        1,
      );

      await _closeStore(activeStore);
      activeStore = null;
      final reopenedDb = VentioDriftDatabase(NativeDatabase(file));
      expect(identical(firstDb, reopenedDb), isFalse);
      await reopenedDb.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDb);
      await LocalDatabaseService.initialize();
      activeStore = AppStore();
      await activeStore!.runtime.initialize(hydrateHeavyData: false);
      await activeStore!.runtime.ensureHeavyDataLoaded(failOnError: true);

      expect(
        await reopenedDb.customSelect(
          'SELECT COUNT(*) AS c FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(_productId)],
        ).getSingle().then((row) => row.read<int>('c')),
        0,
      );
      expect(
        activeStore!.catalog.products.any((item) => item.id == _productId),
        isFalse,
      );
      expect(
        activeStore!.catalog.products.any(
          (item) => item.id == _pendingProductId && item.isDeleted,
        ),
        isTrue,
      );
      expect(
        await reopenedDb.customSelect(
          'SELECT COUNT(*) AS c FROM products WHERE id = ?',
          variables: <Variable<Object>>[
            Variable<String>(_pendingProductId),
          ],
        ).getSingle().then((row) => row.read<int>('c')),
        1,
      );
    },
  );
}
