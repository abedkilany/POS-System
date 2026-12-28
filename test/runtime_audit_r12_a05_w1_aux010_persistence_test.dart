import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';

const MethodChannel _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

Future<String> _persistedDeviceId(VentioDriftDatabase database) async {
  final row = await database.customSelect(
    "SELECT value FROM settings WHERE key = 'sync_device_id_v1'",
  ).getSingle();
  return row.read<String>('value');
}

Future<void> _attachIsolatedDatabase(File file) async {
  final database = VentioDriftDatabase(NativeDatabase(file));
  await database.initializeFoundation();
  await LocalDatabaseService.useSqliteDatabaseForTesting(database);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('R12 AUX-010 reads and writes startup identity across SQLite reopen',
      () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorageChannel, (call) async => null);

    final directory = await Directory.systemTemp.createTemp('r12_a05_aux010_');
    final file = File('${directory.path}/isolated.sqlite');
    AppStore? store;
    AppStore? restarted;
    try {
      await _attachIsolatedDatabase(file);
      store = AppStore();
      await store.runtime.initialize(hydrateHeavyData: false);
      final initializedDeviceId = store.runtime.identity.deviceId;
      expect(initializedDeviceId, isNotEmpty);

      final firstObserver = VentioDriftDatabase(NativeDatabase(file));
      try {
        expect(await _persistedDeviceId(firstObserver), initializedDeviceId);
      } finally {
        await firstObserver.close();
      }

      store.dispose();
      store = null;
      await LocalDatabaseService.resetForTesting();

      await _attachIsolatedDatabase(file);
      restarted = AppStore();
      await restarted.runtime.initialize(hydrateHeavyData: false);
      expect(restarted.runtime.identity.deviceId, initializedDeviceId);

      final reopenedObserver = VentioDriftDatabase(NativeDatabase(file));
      try {
        expect(await _persistedDeviceId(reopenedObserver), initializedDeviceId);
      } finally {
        await reopenedObserver.close();
      }
    } finally {
      restarted?.dispose();
      store?.dispose();
      await LocalDatabaseService.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
      await directory.delete(recursive: true);
    }
  });
}
