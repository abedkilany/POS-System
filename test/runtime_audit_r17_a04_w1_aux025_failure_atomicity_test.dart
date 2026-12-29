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
    'R17-A04-W1-06 AUX-025.failure_atomicity preserves Direct ACK preimage on late SQLite failure',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);

      final now = DateTime.utc(2026, 12, 29, 12);
      const changeId = 'r17-a04-w1-06-direct-ack-failure';
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: changeId,
          entityType: 'product',
          entityId: 'r17-a04-w1-06-product',
          operation: 'update',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: const <String, dynamic>{'id': 'r17-a04-w1-06-product'},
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

      final peerAcceptedIds = <String>[];
      final peerReadyToAck = Completer<void>();
      final releaseAck = Completer<void>();
      final controller = UnifiedAutoDirectSyncController(
        fixture.store,
        syncRunner: () async {
          final submitted = fixture.store.sync.pendingChangesForTarget(
            'host',
            readyOnly: false,
          );
          peerAcceptedIds.addAll(submitted.map((change) => change.id));
          await fixture.store.sync.markPushInProgress(peerAcceptedIds);
          if (!peerReadyToAck.isCompleted) peerReadyToAck.complete();
          await releaseAck.future;
          // Host has accepted the command; fail the local durable ACK commit.
          await fixture.store.sync.markAcknowledged(peerAcceptedIds);
          return const UnifiedSyncResult(
            ok: true,
            message: 'controlled Direct peer ACK persisted',
            pushed: 1,
          );
        },
      );

      final run = controller.tick();
      await peerReadyToAck.future.timeout(const Duration(seconds: 5));
      final preimage = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(preimage.read<String>('status'), 'inProgress');

      await fixture.database.customStatement('''
        CREATE TRIGGER r17_fail_direct_ack_queue
        BEFORE INSERT ON sync_queue
        WHEN NEW.status = 'synced'
        BEGIN
          SELECT RAISE(ABORT, 'R17 injected Direct ACK persistence failure');
        END;
      ''');
      releaseAck.complete();
      await run.timeout(const Duration(seconds: 5));

      final queueRows = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final eventRows = await fixture.database.customSelect(
        'SELECT is_synced FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final memoryQueueStatus = fixture.store.sync.queue
          .singleWhere((item) => item.changeId == changeId)
          .status;

      expect(peerAcceptedIds, <String>[changeId]);
      expect(queueRows.read<String>('status'), 'inProgress');
      expect(memoryQueueStatus, 'inProgress');
      expect(eventRows.read<int>('is_synced'), 0);
    },
  );
}
