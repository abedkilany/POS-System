import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test(
    'M03 overlapping Direct Host reloads restore one pending outbox row',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.host,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);

      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'direct'),
      );
      await fixture.store.runtime.updateDeviceName(
        'M03 concurrent Direct Host outbox',
      );
      final changeId = fixture.store.sync.pendingChanges.single.id;
      await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');

      await Future.wait<void>([
        fixture.store.runtime.reloadAllAfterDatabaseChange(),
        fixture.store.runtime.reloadAllAfterDatabaseChange(),
      ]);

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

      final eventRows = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final queueRows = await fixture.database.customSelect(
        'SELECT change_id, target, status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).get();
      expect(eventRows.read<int>('row_count'), 1);
      expect(queueRows, hasLength(1));
      expect(queueRows.single.read<String>('change_id'), changeId);
      expect(queueRows.single.read<String>('target'), 'host');
      expect(queueRows.single.read<String>('status'), 'pending');
    },
  );
}
