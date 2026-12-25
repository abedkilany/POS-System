import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, Object?>> _syncRows(M03Fixture fixture) async {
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
    'M03 data reload reconciles an unsynced Client change missing its queue row',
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
        secret: 'M03-local-reconcile-secret',
      ).save();
      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
      );
      await fixture.store.runtime.updateDeviceName('M03 reconcile fixture');

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      final changeId = fixture.store.sync.pendingChanges.single.id;
      final before = await _syncRows(fixture);
      final beforeChanges =
          jsonDecode(before[SyncSqliteStore.syncChangesKey]! as String)
              as List<dynamic>;
      final beforeQueue =
          jsonDecode(before[SyncSqliteStore.syncQueueKey]! as String)
              as List<dynamic>;
      expect(beforeChanges, hasLength(1));
      expect(beforeQueue, hasLength(1));
      expect((beforeChanges.single as Map<String, dynamic>)['id'], changeId);
      expect((beforeQueue.single as Map<String, dynamic>)['changeId'], changeId);

      await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');
      final gap = await _syncRows(fixture);
      expect(
        jsonDecode(gap[SyncSqliteStore.syncChangesKey]! as String),
        hasLength(1),
      );
      expect(
        jsonDecode(gap[SyncSqliteStore.syncQueueKey]! as String),
        isEmpty,
      );

      await fixture.store.runtime.reloadAllAfterDatabaseChange();

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingChanges.single.id, changeId);
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      expect(fixture.store.sync.pendingQueue.single.changeId, changeId);
      expect(fixture.store.sync.pendingQueue.single.target, 'host');
      expect(fixture.store.sync.pendingQueue.single.status, 'pending');
      final after = await _syncRows(fixture);
      final afterChanges =
          jsonDecode(after[SyncSqliteStore.syncChangesKey]! as String)
              as List<dynamic>;
      final afterQueue =
          jsonDecode(after[SyncSqliteStore.syncQueueKey]! as String)
              as List<dynamic>;
      expect((afterChanges.single as Map<String, dynamic>)['id'], changeId);
      expect(afterQueue, hasLength(1));
      expect((afterQueue.single as Map<String, dynamic>)['changeId'], changeId);
      expect(after[SyncSqliteStore.syncSequenceKey],
          before[SyncSqliteStore.syncSequenceKey]);

      await fixture.store.runtime.reloadAllAfterDatabaseChange();

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      final afterReplay = await _syncRows(fixture);
      expect(afterReplay, after);
      final replayedQueue =
          jsonDecode(afterReplay[SyncSqliteStore.syncQueueKey]! as String)
              as List<dynamic>;
      expect(replayedQueue, hasLength(1));
      expect((replayedQueue.single as Map<String, dynamic>)['changeId'],
          changeId);
    },
  );

  test(
    'M03 Client reload does not reconcile another device pending change',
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
        secret: 'M03-other-device-boundary-secret',
      ).save();
      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
      );
      await fixture.store.runtime.updateDeviceName('M03 local pending identity');
      final changeId = fixture.store.sync.pendingChanges.single.id;
      const otherDeviceId = 'm03-unrelated-client-device';
      await fixture.database.customStatement(
        'UPDATE sync_events SET device_id = ? WHERE id = ?',
        <Object?>[otherDeviceId, changeId],
      );
      await fixture.database.customStatement(
        'UPDATE pending_sync_changes SET device_id = ? WHERE event_id = ?',
        <Object?>[otherDeviceId, changeId],
      );
      await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');

      await fixture.store.runtime.reloadAllAfterDatabaseChange();

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingChanges.single.id, changeId);
      expect(fixture.store.sync.pendingChanges.single.deviceId, otherDeviceId);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      final persistedQueue = await _syncRows(fixture);
      expect(
        jsonDecode(persistedQueue[SyncSqliteStore.syncQueueKey]! as String),
        isEmpty,
      );
    },
  );

  test(
    'M03 queue-write failure leaves the reconciled Client row only in memory',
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
        secret: 'M03-reconcile-failure-secret',
      ).save();
      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
      );
      await fixture.store.runtime.updateDeviceName('M03 reconcile failure');
      final changeId = fixture.store.sync.pendingChanges.single.id;
      await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_fail_reconcile_queue_insert
        BEFORE INSERT ON sync_queue
        WHEN NEW.change_id = '$changeId'
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected outbox reconciliation failure');
        END;
      ''');

      await expectLater(
        fixture.store.runtime.reloadAllAfterDatabaseChange(),
        throwsA(predicate<Object>((error) => error
            .toString()
            .contains('M03 injected outbox reconciliation failure'))),
      );

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      expect(fixture.store.sync.pendingQueue.single.changeId, changeId);
      final durableQueue = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(durableQueue.read<int>('row_count'), 0);
    },
  );

  test(
    'M03 concurrent reloads create one queue row for one local Client change',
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
        secret: 'M03-concurrent-reconcile-secret',
      ).save();
      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
      );
      await fixture.store.runtime.updateDeviceName('M03 concurrent reconcile');
      final changeId = fixture.store.sync.pendingChanges.single.id;
      await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');

      await Future.wait<void>([
        fixture.store.runtime.reloadAllAfterDatabaseChange(),
        fixture.store.runtime.reloadAllAfterDatabaseChange(),
      ]);

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      expect(fixture.store.sync.pendingQueue.single.changeId, changeId);
      final durableQueue = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(durableQueue.read<int>('row_count'), 1);
    },
  );

  test(
    'M03 Client reopen restores one durable queue row for an unsynced change',
    () async {
      final root = Directory.systemTemp.createTempSync('m03-sync-reopen-');
      final file = File('${root.path}/store.sqlite');
      final secureValues = <String, String>{};
      addTearDown(() => root.deleteSync(recursive: true));
      var fixture = await M03Fixture.open(
        file: file,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
        secureStorageValues: secureValues,
      );
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: false,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'M03-reopen-reconcile-secret',
      ).save();
      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
      );
      await fixture.store.runtime.updateDeviceName('M03 reopen reconcile');
      final changeId = fixture.store.sync.pendingChanges.single.id;
      await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');
      await fixture.close();

      fixture = await M03Fixture.open(
        file: file,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
        secureStorageValues: secureValues,
      );

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingChanges.single.id, changeId);
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      expect(fixture.store.sync.pendingQueue.single.changeId, changeId);
      expect(fixture.store.sync.pendingQueue.single.target, 'host');
      expect(fixture.store.sync.pendingQueue.single.status, 'pending');
      final durable = await fixture.database.customSelect(
        'SELECT c.id AS change_id, q.change_id AS queue_change_id, '
        'q.target AS queue_target, q.status AS queue_status '
        'FROM sync_events c LEFT JOIN sync_queue q ON q.change_id = c.id '
        'WHERE c.id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(durable.read<String>('change_id'), changeId);
      expect(durable.read<String>('queue_change_id'), changeId);
      expect(durable.read<String>('queue_target'), 'host');
      expect(durable.read<String>('queue_status'), 'pending');
    },
  );

  test(
    'M03 Client reload does not queue an already-synced local change',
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
        secret: 'M03-synced-boundary-secret',
      ).save();
      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
      );
      await fixture.store.runtime.updateDeviceName('M03 already synced identity');
      final changeId = fixture.store.sync.pendingChanges.single.id;
      await fixture.database.customStatement(
        'UPDATE sync_events SET is_synced = 1, synced_at = ? WHERE id = ?',
        <Object?>['2026-04-01T12:00:00.000Z', changeId],
      );
      await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');

      await fixture.store.runtime.reloadAllAfterDatabaseChange();

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingChanges.single.id, changeId);
      expect(fixture.store.sync.pendingChanges.single.isSynced, isTrue);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      final durableQueue = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(durableQueue.read<int>('row_count'), 0);
    },
  );

  test(
    'M03 Client reload repairs a stale synced queue row only once',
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
        secret: 'M03-stale-queue-retry-secret',
      ).save();
      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
      );
      await fixture.store.runtime.updateDeviceName('M03 stale queue repair');
      final changeId = fixture.store.sync.pendingChanges.single.id;
      await fixture.database.customStatement(
        "UPDATE sync_queue SET status = 'synced', attempts = 3, "
        "last_error = 'stale status', next_retry_at = '2026-04-01T12:00:00.000Z' "
        'WHERE change_id = ?',
        <Object?>[changeId],
      );

      await fixture.store.runtime.reloadAllAfterDatabaseChange();

      expect(fixture.store.sync.pendingQueue, hasLength(1));
      expect(fixture.store.sync.pendingQueue.single.changeId, changeId);
      expect(fixture.store.sync.pendingQueue.single.status, 'pending');
      expect(fixture.store.sync.pendingQueue.single.nextRetryAt, isNull);
      final repaired = await _syncRows(fixture);
      final repairedQueue =
          jsonDecode(repaired[SyncSqliteStore.syncQueueKey]! as String)
              as List<dynamic>;
      expect(repairedQueue, hasLength(1));
      expect(
        (repairedQueue.single as Map<String, dynamic>)['status'],
        'pending',
      );
      expect(
        (repairedQueue.single as Map<String, dynamic>)['nextRetryAt'],
        isNull,
      );

      await fixture.store.runtime.reloadAllAfterDatabaseChange();

      expect(await _syncRows(fixture), repaired);
      expect(fixture.store.sync.pendingQueue.single.status, 'pending');
      expect(fixture.store.sync.pendingQueue.single.nextRetryAt, isNull);
    },
  );
}
