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

void main() {
  test(
    'M03 clearing a local pending identity update removes its change and queue rows',
    () async {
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

      expect(fixture.store.sync.activeClientPendingCount, 1);
      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingChanges.single.entityType, 'app_identity');
      expect(fixture.store.sync.pendingChanges.single.operation, 'update');
      final pendingChangeId = fixture.store.sync.pendingChanges.single.id;
      final before = await _syncStateRows(fixture);
      final beforeChanges =
          jsonDecode(before[SyncSqliteStore.syncChangesKey]! as String)
              as List<dynamic>;
      final beforeQueue =
          jsonDecode(before[SyncSqliteStore.syncQueueKey]! as String)
              as List<dynamic>;
      expect(beforeChanges, hasLength(1));
      expect(beforeQueue, hasLength(1));
      expect((beforeChanges.single as Map<String, dynamic>)['id'],
          pendingChangeId);
      expect((beforeQueue.single as Map<String, dynamic>)['changeId'],
          pendingChangeId);

      final removed =
          await fixture.store.sync.clearLocalOnlyPendingSyncChanges();

      expect(removed, 1);
      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      expect(fixture.store.sync.activeClientPendingCount, 0);
      final after = await _syncStateRows(fixture);
      final afterChanges =
          jsonDecode(after[SyncSqliteStore.syncChangesKey]! as String)
              as List<dynamic>;
      final afterQueue =
          jsonDecode(after[SyncSqliteStore.syncQueueKey]! as String)
              as List<dynamic>;
      expect(afterChanges, isEmpty);
      expect(afterQueue, isEmpty);
      expect(after[SyncSqliteStore.syncSequenceKey],
          before[SyncSqliteStore.syncSequenceKey]);
      expect(pendingChangeId, isNotEmpty);
    },
  );
}
