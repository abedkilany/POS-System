import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/core/sync_unified/sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A04-W1-01 AUX-011.concurrency coalesces overlapping automatic LAN sync triggers',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      addTearDown(fixture.close);

      final now = DateTime.utc(2026, 12, 29, 12);
      const changeId = 'r17-a04-w1-01-overlap-change';
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: changeId,
          entityType: 'product',
          entityId: 'r17-a04-w1-01-product',
          operation: 'update',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: const <String, dynamic>{'id': 'r17-a04-w1-01-product'},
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

      await const LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: true,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'r17-a04-w1-01-secret',
      ).save();

      final entered = Completer<void>();
      final release = Completer<void>();
      var transportCalls = 0;
      final controller = UnifiedAutoLanSyncController(
        fixture.store,
        syncRunner: (_, __) async {
          transportCalls++;
          if (!entered.isCompleted) entered.complete();
          await release.future;
          return const UnifiedSyncResult(ok: true, message: 'controlled peer ack');
        },
      );

      final firstTrigger = controller.runClientSync();
      await entered.future.timeout(const Duration(seconds: 5));
      await controller.runClientSync();

      expect(transportCalls, 1);
      expect(
        await LocalDatabaseService.pendingSyncQueueCountForTarget(
          'host',
          readyOnly: false,
        ),
        1,
        reason: 'the independent SQLite queue readback must retain the in-flight command',
      );

      release.complete();
      await firstTrigger;
      expect(transportCalls, 1);
      expect(
        await LocalDatabaseService.pendingSyncQueueCountForTarget(
          'host',
          readyOnly: false,
        ),
        1,
      );
    },
  );
}
