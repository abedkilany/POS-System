import 'dart:convert';
import 'dart:io';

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
    final directory = await Directory.systemTemp.createTemp('audit-w19-sync-');
    final databasePath =
        '${directory.path}${Platform.pathSeparator}settings.sqlite';
    var db = VentioDriftDatabase(NativeDatabase(File(databasePath)));
    await db.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(db);
    addTearDown(() async {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    });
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
    // Replaying the same save models a retry after an ambiguous local
    // completion; the key-value record must remain a single current value.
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

    await LocalDatabaseService.resetForTesting();
    db = VentioDriftDatabase(NativeDatabase(File(databasePath)));
    await db.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(db);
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

    final before =
        LocalDatabaseService.testingRawValue(DirectSyncSettings.storageKey);
    final settings = DirectSyncSettings.load();

    expect(
        LocalDatabaseService.testingRawValue(DirectSyncSettings.storageKey),
        before);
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
    final reloaded = DirectSyncSettings.load();

    expect(reloaded.peerDeviceId, 'DV-HOST-PROVISIONAL');
    expect(reloaded.hasBootstrapConfiguration, isTrue);
    expect(reloaded.setupComplete, isFalse);
    expect(reloaded.isConfigured, isFalse);
  });

  test('concurrent Direct settings saves persist one complete configuration',
      () async {
    final directory = await Directory.systemTemp.createTemp('audit-w19-race-');
    final databasePath =
        '${directory.path}${Platform.pathSeparator}settings.sqlite';
    final db = VentioDriftDatabase(NativeDatabase(File(databasePath)));
    await db.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(db);
    addTearDown(() async {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    });
    const first = DirectSyncSettings(
      apiBaseUrl: 'https://first-sync.example.invalid',
      peerDeviceId: 'DV-W19-FIRST',
      setupComplete: true,
      autoSyncEnabled: true,
      iceTransportPolicy: 'relay',
      iceCandidatePoolSize: 3,
    );
    const second = DirectSyncSettings(
      apiBaseUrl: 'https://second-sync.example.invalid',
      peerDeviceId: 'DV-W19-SECOND',
      setupComplete: false,
      autoSyncEnabled: false,
      iceTransportPolicy: 'all',
      iceCandidatePoolSize: 9,
    );

    await Future.wait<void>(<Future<void>>[first.save(), second.save()]);
    await LocalDatabaseService.flushPendingWrites();

    final rows = await db.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <Variable<Object>>[
        Variable<String>(DirectSyncSettings.storageKey),
      ],
    ).get();
    expect(rows, hasLength(1));
    final stored = DirectSyncSettings.fromJson(
        jsonDecode(rows.single.read<String>('value')) as Map<String, dynamic>);
    final isFirst = stored.apiBaseUrl == first.apiBaseUrl &&
        stored.peerDeviceId == first.peerDeviceId &&
        stored.setupComplete == first.setupComplete &&
        stored.autoSyncEnabled == first.autoSyncEnabled &&
        stored.iceTransportPolicy == first.iceTransportPolicy &&
        stored.iceCandidatePoolSize == first.iceCandidatePoolSize;
    final isSecond = stored.apiBaseUrl == second.apiBaseUrl &&
        stored.peerDeviceId == second.peerDeviceId &&
        stored.setupComplete == second.setupComplete &&
        stored.autoSyncEnabled == second.autoSyncEnabled &&
        stored.iceTransportPolicy == second.iceTransportPolicy &&
        stored.iceCandidatePoolSize == second.iceCandidatePoolSize;
    expect(isFirst || isSecond, isTrue);
    final loaded = DirectSyncSettings.load();
    expect(loaded.apiBaseUrl, stored.apiBaseUrl);
    expect(loaded.peerDeviceId, stored.peerDeviceId);
    expect(loaded.setupComplete, stored.setupComplete);
    expect(loaded.autoSyncEnabled, stored.autoSyncEnabled);
    expect(loaded.iceTransportPolicy, stored.iceTransportPolicy);
    expect(loaded.iceCandidatePoolSize, stored.iceCandidatePoolSize);
  });
}
