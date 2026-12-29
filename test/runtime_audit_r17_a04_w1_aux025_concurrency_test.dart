import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A04-W1-04 AUX-025.concurrency coalesces overlapping Direct peer sync runs',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);
      expect(fixture.store.runtime.identity.activeSyncTransportNormalized, 'direct');

      final now = DateTime.utc(2026, 12, 29, 12);
      const changeId = 'r17-a04-w1-04-direct-overlap-change';
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: changeId,
          entityType: 'product',
          entityId: 'r17-a04-w1-04-product',
          operation: 'update',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: const <String, dynamic>{'id': 'r17-a04-w1-04-product'},
          storeId: fixture.store.runtime.identity.storeId,
          branchId: fixture.store.runtime.identity.branchId,
          storeEpoch: fixture.store.runtime.identity.storeEpoch,
        ),
      );
      await LocalDatabaseService.upsertSyncQueueItem(
        SyncQueueItem(
          id: '$changeId-host',
          changeId: changeId,
          target: 'host',
          status: 'pending',
          attempts: 0,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_changes_v1');
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_queue_v1');

      final peerRequestEntered = Completer<void>();
      final releasePeerAck = Completer<void>();
      final peerReceivedChangeIds = <String>[];
      var peerRequests = 0;
      final controller = UnifiedAutoDirectSyncController(
        fixture.store,
        syncRunner: () async {
          peerRequests++;
          final submitted = fixture.store.sync.pendingChangesForTarget(
            'host',
            readyOnly: false,
          );
          peerReceivedChangeIds.addAll(submitted.map((change) => change.id));
          await fixture.store.sync.markPushInProgress(
            submitted.map((change) => change.id),
          );
          if (!peerRequestEntered.isCompleted) peerRequestEntered.complete();
          await releasePeerAck.future;
          await fixture.store.sync.markAcknowledged(peerReceivedChangeIds);
          return UnifiedSyncResult(
            ok: true,
            message: 'controlled Direct peer acknowledged command',
            pushed: peerReceivedChangeIds.length,
          );
        },
      );

      final firstRun = controller.tick();
      await peerRequestEntered.future.timeout(const Duration(seconds: 5));
      await controller.tick();

      expect(peerRequests, 1);
      expect(peerReceivedChangeIds, <String>[changeId]);
      final inProgressRows = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(inProgressRows.read<String>('status'), 'inProgress');

      releasePeerAck.complete();
      await firstRun;
      final queueRows = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final eventRows = await fixture.database.customSelect(
        'SELECT is_synced FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();

      expect(peerRequests, 1);
      expect(queueRows.read<String>('status'), 'synced');
      expect(eventRows.read<int>('is_synced'), 1);
      expect(
        fixture.store.sync.queue.singleWhere((item) => item.changeId == changeId).status,
        'synced',
      );
    },
  );
}
