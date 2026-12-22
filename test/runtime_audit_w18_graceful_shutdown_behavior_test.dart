import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';

const MethodChannel _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('graceful shutdown drains local state and reopened SQLite retains it',
      () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorageChannel, (call) async {
      switch (call.method) {
        case 'read':
          return null;
        case 'readAll':
          return <String, String>{};
        case 'containsKey':
          return false;
        default:
          return null;
      }
    });
    await LocalDatabaseService.resetForTesting();
    final directory = await Directory.systemTemp.createTemp('t01c_w18_shutdown_');
    final file = File('${directory.path}/isolated.sqlite');
    AppStore? store;
    try {
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);

      store = AppStore();
      await store.runtime.initialize(hydrateHeavyData: false);
      await LocalDatabaseService.setString(
        'w18_graceful_shutdown_fixture',
        'committed-before-close',
      );

      await store.runtime.prepareForShutdown();
      store.dispose();
      store = null;
      await SqliteMigrationManager.shutdown(maxAttempts: 1);

      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      expect(
        await LocalDatabaseService.getString('w18_graceful_shutdown_fixture'),
        'committed-before-close',
      );
    } finally {
      store?.dispose();
      await LocalDatabaseService.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
      await directory.delete(recursive: true);
    }
  });
}
