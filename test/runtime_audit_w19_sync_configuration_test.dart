import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  tearDown(() async {
    await LocalDatabaseService.flushPendingWrites();
    LocalDatabaseService.clearInMemoryStoreForTesting();
  });

  test('Direct sync configuration persists and reloads its complete local state',
      () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(db);
    addTearDown(LocalDatabaseService.resetForTesting);
    const settings = DirectSyncSettings(
      apiBaseUrl: 'https://sync.example.invalid',
      peerDeviceId: 'DV-HOST-17',
      setupComplete: true,
      autoSyncEnabled: false,
      stunServers: <String>['stun:one.invalid:3478', 'stun:two.invalid:3478'],
      turnServers: <DirectIceServer>[
        DirectIceServer(
          urls: <String>['turn:relay.invalid:3478', 'turns:relay.invalid:5349'],
          username: 'fixture-user',
          credential: 'fixture-secret',
        ),
      ],
      iceTransportPolicy: 'relay',
      iceCandidatePoolSize: 7,
    );

    await settings.save();

    final rows = await db.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <Variable<Object>>[
        Variable<String>(DirectSyncSettings.storageKey),
      ],
    ).get();
    expect(rows, hasLength(1));
    final storedJson = rows.single.read<String>('value');
    expect(jsonDecode(storedJson)['peerDeviceId'], 'DV-HOST-17');
    final reopened = DirectSyncSettings.load();
    expect(reopened.apiBaseUrl, 'https://sync.example.invalid');
    expect(reopened.peerDeviceId, 'DV-HOST-17');
    expect(reopened.setupComplete, isTrue);
    expect(reopened.autoSyncEnabled, isFalse);
    expect(reopened.iceTransportPolicy, 'relay');
    expect(reopened.iceCandidatePoolSize, 7);
    expect(reopened.iceServers, <Map<String, dynamic>>[
      <String, dynamic>{'urls': 'stun:one.invalid:3478'},
      <String, dynamic>{'urls': 'stun:two.invalid:3478'},
      <String, dynamic>{
        'urls': <String>['turn:relay.invalid:3478', 'turns:relay.invalid:5349'],
        'username': 'fixture-user',
        'credential': 'fixture-secret',
      },
    ]);
    expect(reopened.isConfigured, isTrue);
  });

  test('invalid stored Direct configuration fails closed to an unpaired state',
      () {
    LocalDatabaseService.useInMemoryStoreForTesting(<String, String>{
      DirectSyncSettings.storageKey: '{not-json',
    });

    final settings = DirectSyncSettings.load();

    expect(settings.peerDeviceId, isEmpty);
    expect(settings.setupComplete, isFalse);
    expect(settings.hasBootstrapConfiguration, isFalse);
    expect(settings.isConfigured, isFalse);
  });

  test('provisional bootstrap settings stay unusable until setup is complete',
      () async {
    LocalDatabaseService.useInMemoryStoreForTesting();
    const provisional = DirectSyncSettings(
      apiBaseUrl: 'https://sync.example.invalid',
      peerDeviceId: 'DV-HOST-PROVISIONAL',
      setupComplete: false,
      autoSyncEnabled: true,
    );

    await provisional.save();
    final afterRestart = DirectSyncSettings.load();

    expect(afterRestart.peerDeviceId, 'DV-HOST-PROVISIONAL');
    expect(afterRestart.hasBootstrapConfiguration, isTrue);
    expect(afterRestart.setupComplete, isFalse);
    expect(afterRestart.isConfigured, isFalse);
  });
}
