import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _LateAckFailurePeer extends LanSyncService {
  _LateAckFailurePeer(super.store);

  bool ackAcceptedByHost = false;
  int pullCalls = 0;
  late String acknowledgedChangeId;

  @override
  Future<LanSyncResult> pushPendingOnly(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    final ids = store.sync.pendingChangesForTarget('host')
        .map((change) => change.id)
        .toList(growable: false);
    acknowledgedChangeId = ids.single;
    await store.sync.markPushInProgress(ids);
    ackAcceptedByHost = true;
    try {
      await store.sync.markAcknowledged(ids);
      return const LanSyncResult(ok: true, message: 'Host ACK persisted');
    } catch (error) {
      await store.sync.markFailed(ids, error.toString());
      return LanSyncResult(ok: false, message: 'Host ACK persistence failed: $error');
    }
  }

  @override
  Future<LanSyncResult> pullChangesOnly(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    pullCalls += 1;
    return const LanSyncResult(ok: true, message: 'unexpected pull');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A04-W3-02 AUX-024.failure_atomicity keeps ACK persistence failure retryable',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      addTearDown(fixture.close);
      await const LanSyncSettings(
        host: 'r17-late-ack-fixture',
        port: 8787,
        autoSyncEnabled: true,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'r17-w3-aux024-secret',
      ).save();
      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(
          activeSyncTransport: 'lan',
        ),
      );
      await fixture.store.runtime.updateDeviceName('R17 W3 ACK retry draft');
      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));

      final peer = _LateAckFailurePeer(fixture.store);
      final controller = UnifiedAutoLanSyncController(
        fixture.store,
        syncRunner: (settings, onProgress) => LanSyncTransportAdapter(
          service: peer,
          settings: settings,
        ).syncNow(onProgress: onProgress),
      );
      const triggerName = 'r17_w3_aux024_abort_synced_queue_insert';
      final changeId = fixture.store.sync.pendingChanges.single.id;
      await fixture.database.customStatement('''
        CREATE TRIGGER $triggerName BEFORE INSERT ON sync_queue
        WHEN NEW.change_id = '$changeId' AND NEW.status = 'synced'
        BEGIN SELECT RAISE(ABORT, 'R17 late ACK queue persistence fault'); END
      ''');

      try {
        await controller.runClientSync();

        expect(peer.ackAcceptedByHost, isTrue);
        expect(peer.pullCalls, 0);
        expect(peer.acknowledgedChangeId, changeId);
        final visibleChange = fixture.store.sync.changes.singleWhere(
          (change) => change.id == changeId,
        );
        final visibleQueue = fixture.store.sync.queue.singleWhere(
          (item) => item.changeId == changeId,
        );
        expect(visibleChange.isSynced, isFalse);
        expect(visibleQueue.status, 'failed');

        final eventRow = await fixture.database.customSelect(
          "SELECT is_synced FROM sync_events WHERE id = '$changeId'",
        ).getSingle();
        final pendingRows = await fixture.database.customSelect(
          "SELECT event_id FROM pending_sync_changes WHERE event_id = '$changeId'",
        ).get();
        final queueRow = await fixture.database.customSelect(
          "SELECT status FROM sync_queue WHERE change_id = '$changeId'",
        ).getSingle();
        expect(eventRow.read<int>('is_synced'), 0);
        expect(pendingRows, hasLength(1));
        expect(queueRow.read<String>('status'), 'failed');
      } finally {
        await fixture.database.customStatement('DROP TRIGGER IF EXISTS $triggerName');
      }
    },
  );
}
