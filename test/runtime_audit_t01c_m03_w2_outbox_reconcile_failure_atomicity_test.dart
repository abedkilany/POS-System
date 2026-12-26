import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, String>> _durableSyncRows(M03Fixture fixture) async {
  final rows = await fixture.database.customSelect(
    'SELECT key, value FROM local_key_values WHERE key IN (?, ?, ?) ORDER BY key',
    variables: <Variable<Object>>[
      Variable<String>(SyncSqliteStore.syncChangesKey),
      Variable<String>(SyncSqliteStore.syncQueueKey),
      Variable<String>(SyncSqliteStore.syncSequenceKey),
    ],
  ).get();
  return <String, String>{
    for (final row in rows) row.read<String>('key'): row.read<String>('value'),
  };
}

void main() {
  test(
    'M03 outbox reconciliation keeps an in-memory repair after queue persistence aborts',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      const triggerName = 'm03_abort_reconcile_queue_write';
      addTearDown(() async {
        await fixture.database.customStatement(
          'DROP TRIGGER IF EXISTS $triggerName',
        );
        await fixture.close();
      });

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

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      final changeId = fixture.store.sync.pendingChanges.single.id;

      await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');
      final gap = await _durableSyncRows(fixture);
      expect(
        jsonDecode(gap[SyncSqliteStore.syncChangesKey]!),
        hasLength(1),
      );
      expect(jsonDecode(gap[SyncSqliteStore.syncQueueKey]!), isEmpty);

      await fixture.database.customStatement('''
        CREATE TRIGGER $triggerName
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = '${SyncSqliteStore.syncQueueKey}'
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected queue persistence failure');
        END
      ''');

      // Reconciliation repairs memory before _saveSyncStateOnly writes SQLite.
      // The SQLite trigger aborts that queue write; the loader catches/logs it.
      await fixture.store.runtime.reloadAllAfterDatabaseChange();

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingChanges.single.id, changeId);
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      expect(fixture.store.sync.pendingQueue.single.changeId, changeId);
      final afterFailure = await _durableSyncRows(fixture);
      expect(
        jsonDecode(afterFailure[SyncSqliteStore.syncChangesKey]!),
        hasLength(1),
      );
      expect(jsonDecode(afterFailure[SyncSqliteStore.syncQueueKey]!), isEmpty);

      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS $triggerName',
      );
    },
  );
}
