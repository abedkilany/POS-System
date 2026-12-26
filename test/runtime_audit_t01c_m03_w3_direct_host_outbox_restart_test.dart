import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test(
    'M03 Direct Host restart rebuilds its missing pending outbox row once',
    () async {
      final root = Directory.systemTemp.createTempSync('m03-direct-host-outbox-');
      addTearDown(() => root.deleteSync(recursive: true));
      final file = File('${root.path}${Platform.pathSeparator}store.sqlite');
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: file,
        role: DeviceRole.host,
        syncMode: SyncMode.directConnected,
        secureStorageValues: secureValues,
      );
      addTearDown(() => fixture.close());

      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'direct'),
      );
      await fixture.store.runtime.updateDeviceName(
        'M03 Direct Host outbox restart',
      );
      final changeId = fixture.store.sync.pendingChanges.single.id;
      expect(fixture.store.runtime.identity.isHost, isTrue);
      expect(
        fixture.store.runtime.identity.activeSyncTransportNormalized,
        'direct',
      );
      await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');
      final missingQueue = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(missingQueue.read<int>('row_count'), 0);
      await fixture.close();

      fixture = await M03Fixture.open(
        file: file,
        role: DeviceRole.host,
        syncMode: SyncMode.directConnected,
        secureStorageValues: secureValues,
      );

      expect(fixture.store.runtime.identity.isHost, isTrue);
      expect(
        fixture.store.runtime.identity.activeSyncTransportNormalized,
        'direct',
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

      await fixture.store.runtime.reloadAllAfterDatabaseChange();
      final replayed = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(replayed.read<int>('row_count'), 1);
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      expect(fixture.store.sync.pendingQueue.single.changeId, changeId);
      final serialized = await LocalDatabaseService.getString(
        SyncSqliteStore.syncQueueKey,
      );
      final queueItems = jsonDecode(serialized!) as List<dynamic>;
      expect(queueItems, hasLength(1));
      expect(
        (queueItems.single as Map<String, dynamic>)['changeId'],
        changeId,
      );
    },
  );
}
