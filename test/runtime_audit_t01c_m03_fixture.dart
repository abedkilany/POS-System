import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

class LostCommitResponseDatabase extends VentioDriftDatabase {
  LostCommitResponseDatabase({File? file})
      : super(file == null ? NativeDatabase.memory() : NativeDatabase(file));

  bool dropNextResult = false;

  @override
  Future<T> transaction<T>(
    Future<T> Function() action, {
    bool requireNew = false,
  }) async {
    final dropResult = dropNextResult;
    if (dropResult) dropNextResult = false;
    final result = await super.transaction(action, requireNew: requireNew);
    if (dropResult) throw StateError('Fixture discarded committed result');
    return result;
  }
}

class M03Fixture {
  M03Fixture._(this.store, this.database, this._close);

  static const ownerPassword = 'M03FixturePass123';
  static const _storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  final AppStore store;
  final VentioDriftDatabase database;
  final Future<void> Function() _close;

  Future<void> close() => _close();

  static Future<M03Fixture> open({
    File? file,
    DeviceRole role = DeviceRole.host,
    SyncMode syncMode = SyncMode.localOnly,
    Map<String, String>? secureStorageValues,
    bool useProductionStorePolicy = false,
    String? pairedHostDeviceId,
    bool preserveExistingIdentity = false,
    VentioDriftDatabase? databaseOverride,
  }) async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    final secureValues = secureStorageValues ?? <String, String>{};
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_storage, (call) async {
      switch (call.method) {
        case 'read':
          return secureValues[call.arguments['key']];
        case 'write':
          secureValues[call.arguments['key'] as String] =
              call.arguments['value'] as String;
          return null;
        case 'delete':
          secureValues.remove(call.arguments['key']);
          return null;
        case 'deleteAll':
          secureValues.clear();
          return null;
        case 'containsKey':
          return secureValues.containsKey(call.arguments['key']);
        case 'readAll':
          return Map<String, String>.of(secureValues);
      }
      throw MissingPluginException(call.method);
    });

    await LocalDatabaseService.resetForTesting();
    final database = databaseOverride ?? VentioDriftDatabase(
      file == null ? NativeDatabase.memory() : NativeDatabase(file),
    );
    final store = AppStore();
    var closed = false;
    Future<void> close() async {
      if (closed) return;
      closed = true;
      try {
        await store.runtime.prepareForShutdown();
      } finally {
        store.dispose();
        await LocalDatabaseService.resetForTesting();
        messenger.setMockMethodCallHandler(_storage, null);
      }
    }

    addTearDown(close);
    await database.initializeFoundation();
    await BusinessSqliteStore.markFreshInstallValidated(database);
    await SyncSqliteStore.markSyncMigrationCompleted(database);
    if (useProductionStorePolicy) {
      SqliteMigrationManager.attachDatabaseOverride(database);
    } else {
      await LocalDatabaseService.useSqliteDatabaseForTesting(database);
    }
    await store.runtime.initialize();
    if (!preserveExistingIdentity) {
      await store.security.recoverOnlineStoreOwnerIdentity(
        storeId: 'ST-M03AUDIT',
        branchId: 'BR-M03AUDIT',
        storeName: 'M03 isolated store',
        username: 'owner',
        password: ownerPassword,
        hostDeviceId: role == DeviceRole.client
            ? (pairedHostDeviceId ?? 'm03-local-fixture-host')
            : null,
        deviceRole: role,
        syncMode: syncMode,
      );
      expect(await store.security.login('owner', ownerPassword), isTrue);
    } else if (store.security.activeUser == null) {
      expect(await store.security.login('owner', ownerPassword), isTrue);
    }
    await store.runtime.ensureHeavyDataLoaded(failOnError: true);
    return M03Fixture._(store, database, close);
  }
}

Future<M03Fixture> m03OpenWidgetFixture(
  WidgetTester tester, {
  DeviceRole role = DeviceRole.host,
  SyncMode syncMode = SyncMode.localOnly,
}) async =>
    (await tester.runAsync(() => M03Fixture.open(
      role: role,
      syncMode: syncMode,
    )))!;

Widget m03App(Widget home) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: home,
    );

void m03UseWideView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

class M03SavePicker extends FilePicker {
  M03SavePicker(this.destination);

  final String? destination;
  final requests = <String>[];

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    requests.add(fileName ?? '');
    return destination;
  }
}

void m03UsePicker(FilePicker picker) {
  final previous = FilePicker.platform;
  FilePicker.platform = picker;
  addTearDown(() => FilePicker.platform = previous);
}

// The file writer runs on the real I/O event loop in widget tests.
Future<Object?> m03ReadWrittenJson(File output) async {
  final timer = Stopwatch()..start();
  while (timer.elapsed < const Duration(seconds: 5)) {
    if (output.existsSync()) {
      try {
        return jsonDecode(output.readAsStringSync());
      } on FormatException {
        // The file can become visible before the write completes.
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('No complete JSON emitted to ${output.path}');
}
