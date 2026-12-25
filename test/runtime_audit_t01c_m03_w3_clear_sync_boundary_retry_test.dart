import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, Object?>> _syncStateRows(M03Fixture fixture) async {
  final rows = await fixture.database.customSelect(
    'SELECT key, value FROM local_key_values '
    'WHERE key IN (?, ?, ?) ORDER BY key',
    variables: <Variable<Object>>[
      Variable<String>(SyncSqliteStore.syncChangesKey),
      Variable<String>(SyncSqliteStore.syncQueueKey),
      Variable<String>(SyncSqliteStore.syncSequenceKey),
    ],
  ).get();
  return <String, Object?>{
    for (final row in rows) row.read<String>('key'): row.read<String>('value'),
  };
}

Future<M03Fixture> _pendingIdentityFixture() async {
  final fixture = await M03Fixture.open(
    role: DeviceRole.client,
    syncMode: SyncMode.lanOnly,
  );
  await LanSyncSettings(
    host: '127.0.0.1',
    port: 8787,
    autoSyncEnabled: false,
    hostModeEnabled: false,
    setupComplete: true,
    mode: LanSyncDeviceMode.client,
    secret: 'M03-local-paired-client-secret',
  ).save();
  await fixture.store.sync.updateAppIdentityLocalOnly(
    fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
  );
  await fixture.store.runtime.updateDeviceName('M03 pending identity update');
  return fixture;
}

void main() {
  test(
    'M03 clearing with no eligible pending identity updates is a no-op',
    () async {
      final fixture = await M03Fixture.open();
      final beforeRows = await _syncStateRows(fixture);
      final beforeChanges = fixture.store.sync.pendingChanges;
      final beforeQueue = fixture.store.sync.pendingQueue;
      final beforeCount = fixture.store.sync.pendingCount;

      final removed =
          await fixture.store.sync.clearLocalOnlyPendingSyncChanges();

      expect(removed, 0);
      expect(await _syncStateRows(fixture), beforeRows);
      expect(fixture.store.sync.pendingChanges, beforeChanges);
      expect(fixture.store.sync.pendingQueue, beforeQueue);
      expect(fixture.store.sync.pendingCount, beforeCount);
    },
  );

  test(
    'M03 replaying a completed pending-change clear leaves its durable state stable',
    () async {
      final fixture = await _pendingIdentityFixture();
      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));

      final firstRemoved =
          await fixture.store.sync.clearLocalOnlyPendingSyncChanges();
      final afterFirstClear = await _syncStateRows(fixture);
      final secondRemoved =
          await fixture.store.sync.clearLocalOnlyPendingSyncChanges();

      expect(firstRemoved, 1);
      expect(secondRemoved, 0);
      expect(await _syncStateRows(fixture), afterFirstClear);
      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      final persistedChanges =
          jsonDecode(afterFirstClear[SyncSqliteStore.syncChangesKey]! as String)
              as List<dynamic>;
      final persistedQueue =
          jsonDecode(afterFirstClear[SyncSqliteStore.syncQueueKey]! as String)
              as List<dynamic>;
      expect(persistedChanges, isEmpty);
      expect(persistedQueue, isEmpty);
    },
  );
}
