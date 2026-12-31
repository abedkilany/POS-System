import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LAN Host revocation triggers an isolated client reset and ACK',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    final before = fixture.store.runtime.identity;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final acknowledgement = Completer<Map<String, dynamic>>();
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'wipeRequired': true,
          'action': 'wipe_local_data',
        }));
      } else if (request.uri.path == '/device-wipe-ack') {
        final body = await utf8.decoder.bind(request).join();
        acknowledgement.complete(jsonDecode(body) as Map<String, dynamic>);
        request.response.statusCode = HttpStatus.ok;
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).pullChangesOnly(
      '127.0.0.1',
      port: server.port,
      token: 'm03-lan-token',
    );
    final ack = await acknowledgement.future;

    expect(result.ok, isFalse);
    expect(result.message, 'Device deleted by Host. Local data was wiped.');
    expect(ack, <String, dynamic>{
      'storeId': before.storeId,
      'branchId': before.branchId,
      'deviceId': before.deviceId,
      'deviceToken': before.deviceToken,
    });
    expect(fixture.store.recovery.hasLocalStoreData, isFalse);
    expect(fixture.store.runtime.identity.deviceId, isNot(before.deviceId));
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.localOnly);
  });

  test('malformed LAN access response does not reset the client', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    final before = fixture.store.runtime.identity;
    var acknowledgementSeen = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.write('not-json');
      } else if (request.uri.path == '/device-wipe-ack') {
        acknowledgementSeen = true;
        request.response.statusCode = HttpStatus.ok;
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).pullChangesOnly(
      '127.0.0.1',
      port: server.port,
      token: 'm03-lan-token',
    );

    expect(result.ok, isFalse);
    expect(acknowledgementSeen, isFalse);
    expect(fixture.store.runtime.identity.deviceId, before.deviceId);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.lanOnly);
    expect(fixture.store.recovery.hasLocalStoreData, isTrue);
  });

  test('LAN Host revocation reset survives a fresh application store',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-lan-restart-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    final secureStorage = <String, String>{};
    final fixture = await M03Fixture.open(
      file: databaseFile,
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
      secureStorageValues: secureStorage,
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"wipeRequired":true}');
      } else {
        request.response.statusCode = HttpStatus.ok;
      }
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).pullChangesOnly(
      '127.0.0.1',
      port: server.port,
      token: 'm03-lan-token',
    );
    expect(result.message, 'Device deleted by Host. Local data was wiped.');
    await fixture.close();

    const storageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(storageChannel, (call) async {
      switch (call.method) {
        case 'read':
          return secureStorage[call.arguments['key']];
        case 'write':
          secureStorage[call.arguments['key'] as String] =
              call.arguments['value'] as String;
          return null;
        case 'delete':
          secureStorage.remove(call.arguments['key'] as String);
          return null;
        case 'deleteAll':
          secureStorage.clear();
          return null;
        case 'containsKey':
          return secureStorage.containsKey(call.arguments['key'] as String);
        case 'readAll':
          return Map<String, String>.of(secureStorage);
      }
      throw MissingPluginException(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(storageChannel, null));

    final database = VentioDriftDatabase(NativeDatabase(databaseFile));
    await database.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(database);
    final reopenedStore = AppStore();
    addTearDown(() async {
      await reopenedStore.runtime.prepareForShutdown();
      reopenedStore.dispose();
      await LocalDatabaseService.resetForTesting();
      await database.close();
    });
    await reopenedStore.runtime.initialize();
    await reopenedStore.runtime.ensureHeavyDataLoaded(failOnError: true);

    expect(reopenedStore.runtime.identity.deviceRole, DeviceRole.standalone);
    expect(reopenedStore.runtime.identity.syncMode, SyncMode.localOnly);
    expect(reopenedStore.recovery.hasLocalStoreData, isFalse);
    expect(reopenedStore.sync.queue, isEmpty);
  });
}
