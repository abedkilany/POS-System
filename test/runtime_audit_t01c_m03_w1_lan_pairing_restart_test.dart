import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('successful LAN pairing identity and settings survive a fresh store reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-w1-pair-restart-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/pairing.sqlite');
    final secureStorage = <String, String>{};
    final fixture = await M03Fixture.open(
      file: databaseFile,
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
      secureStorageValues: secureStorage,
    );
    addTearDown(fixture.close);
    final initialIdentity = fixture.store.runtime.identity;
    final snapshot = await fixture.store.recovery.exportUnifiedSnapshotEnvelope(
      kind: 'full_store',
    );
    final chunks = snapshot['snapshotChunks'] as List<dynamic>;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/pairing/claim') {
        await utf8.decoder.bind(request).join();
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'ok': true,
          'storeId': initialIdentity.storeId,
          'branchId': initialIdentity.branchId,
          'hostDeviceId': initialIdentity.hostDeviceId,
          'deviceId': initialIdentity.deviceId,
          'deviceToken': 'm03-w1-restart-pair-token',
        }));
      } else if (request.uri.path == '/snapshot/manifest') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'snapshotManifest': snapshot['snapshotManifest'],
          'totalChunks': snapshot['totalChunks'],
          'snapshotFormat': snapshot['snapshotFormat'],
          'snapshotVersion': snapshot['snapshotVersion'],
          'snapshotKind': snapshot['snapshotKind'],
          'syncGeneratedAt': snapshot['syncGeneratedAt'],
          'syncGeneratedSequence': snapshot['syncGeneratedSequence'],
          'snapshotGeneration': snapshot['snapshotGeneration'],
          'hostSnapshotGeneration': snapshot['hostSnapshotGeneration'],
          'restoreCommandId': snapshot['restoreCommandId'],
          'hostRestoreCommandId': snapshot['hostRestoreCommandId'],
        }));
      } else if (request.uri.path == '/snapshot/chunk') {
        final ordinal = int.parse(request.uri.queryParameters['ordinal']!);
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'chunk': chunks[ordinal],
          'ordinal': ordinal,
          'totalChunks': chunks.length,
        }));
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: 'M03-RESTART-PAIR-01',
    );
    expect(result.ok, isTrue);
    final expectedIdentity = fixture.store.runtime.identity.toJson();
    final expectedSettings = LanSyncSettings.load().toJson();
    expect(expectedIdentity['deviceToken'], 'm03-w1-restart-pair-token');
    await fixture.close();

    const secureStorageChannel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(secureStorageChannel, (call) async {
      switch (call.method) {
        case 'read':
          return secureStorage[call.arguments['key'] as String];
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
    addTearDown(
        () => messenger.setMockMethodCallHandler(secureStorageChannel, null));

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

    expect(reopenedStore.runtime.identity.toJson(), expectedIdentity);
    expect(LanSyncSettings.load().toJson(), expectedSettings);
    expect(reopenedStore.sync.activeSyncTransportNormalized, 'lan');
  });
}
