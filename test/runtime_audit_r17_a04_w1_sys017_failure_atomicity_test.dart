import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _AckFailureHostPeer extends LanSyncService {
  _AckFailureHostPeer(super.store);

  final acceptedIds = <String>[];
  final pullRequests = <String>[];
  final peerReadyToAck = Completer<void>();
  final releaseAck = Completer<void>();

  @override
  Future<LanSyncResult> pushPendingOnly(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    final submitted = store.sync.pendingChangesForTarget(
      'host',
      readyOnly: false,
    );
    acceptedIds.addAll(submitted.map((change) => change.id));
    await store.sync.markPushInProgress(acceptedIds);
    if (!peerReadyToAck.isCompleted) peerReadyToAck.complete();
    await releaseAck.future;

    // The Host has accepted the retry. The Client's durable ACK write will
    // fail at the injected SQLite boundary below.
    await store.sync.markAcknowledged(acceptedIds);
    return const LanSyncResult(ok: true, message: 'Host accepted retry');
  }

  @override
  Future<LanSyncResult> pullChangesOnly(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    pullRequests.add(host);
    return const LanSyncResult(ok: true, message: 'No pull expected');
  }

  @override
  Future<void> compactAfterSuccessfulSync() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await LocalDatabaseService.flushPendingWrites();
    await LocalDatabaseService.resetForTesting();
  });

  test(
    'R17-A04-W1-12 SYS-017.failure_atomicity keeps retry unsynced after late ACK write failure',
    () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      addTearDown(fixture.close);

      const settings = LanSyncSettings(
        host: 'r17-a04-w1-12-host',
        port: 8787,
        autoSyncEnabled: true,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'r17-a04-w1-12-secret',
      );
      await settings.save();

      const changeId = 'r17-a04-w1-12-failed-client-command';
      final now = DateTime.utc(2026, 12, 29, 12);
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: changeId,
          entityType: 'product',
          entityId: 'r17-a04-w1-12-product',
          operation: 'update',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: const <String, dynamic>{'id': 'r17-a04-w1-12-product'},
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
          status: 'failed',
          attempts: 1,
          lastError: 'previous automatic attempt timed out',
          nextRetryAt: now.subtract(const Duration(minutes: 1)),
          createdAt: now,
          updatedAt: now,
        ),
      );
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_changes_v1');
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_queue_v1');

      final peer = _AckFailureHostPeer(fixture.store);
      final controller = UnifiedAutoLanSyncController(
        fixture.store,
        syncRunner: (settings, onProgress) => LanSyncTransportAdapter(
          service: peer,
          settings: settings,
        ).syncNow(onProgress: onProgress),
      );
      final run = controller.runScheduledSync();
      await peer.peerReadyToAck.future.timeout(const Duration(seconds: 5));

      final beforeAckFailure = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(beforeAckFailure.read<String>('status'), 'inProgress');
      await fixture.database.customStatement('''
        CREATE TRIGGER r17_fail_lan_retry_ack
        BEFORE INSERT ON sync_queue
        WHEN NEW.status = 'synced'
        BEGIN
          SELECT RAISE(ABORT, 'R17 injected automatic LAN ACK write failure');
        END;
      ''');
      peer.releaseAck.complete();
      await expectLater(run, throwsA(anything));

      final queue = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final event = await fixture.database.customSelect(
        'SELECT is_synced FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final pendingRows = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes WHERE event_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final memoryQueue = fixture.store.sync.queue
          .singleWhere((item) => item.changeId == changeId);
      final customerReadback = await BusinessSqliteStore.queryCustomers(
        fixture.database,
        query: 'R17 automatic retry Host customer',
      );

      expect(peer.acceptedIds, <String>[changeId]);
      expect(peer.pullRequests, isEmpty);
      expect(queue.read<String>('status'), 'inProgress');
      expect(memoryQueue.status, 'inProgress');
      expect(event.read<int>('is_synced'), 0);
      expect(pendingRows.read<int>('row_count'), 1);
      expect(customerReadback.items, isEmpty);
    },
  );
}
