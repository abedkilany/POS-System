import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/core/sync_unified/sync_contracts.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'helpers/dart_library_source.dart';

import 'runtime_audit_r17_a04_w1_aux025_cross_module_test.dart' as crossModule;
import 'runtime_audit_r17_a04_w1_aux025_direct_controller_sync_test.dart'
    as directPeer;
import 'runtime_audit_r17_a04_w1_aux025_invalid_boundary_test.dart'
    as invalidBoundary;
import 'runtime_audit_r17_a04_w1_aux011_concurrency_test.dart' as lanRoute;
import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  crossModule.main();
  directPeer.main();
  invalidBoundary.main();
  lanRoute.main();

  test(
    'AUX-011 both automatic child routes gate authorized runner and persisted state',
    () async {
      final app = readDartLibrarySource('lib/app_split_01.dart');
      final parent = extractDartMethodSource(
        app,
        'Future<void> _startSyncAfterLogin()',
      );
      expect(parent, contains('_autoSyncController.start()'));
      expect(parent, contains('_autoDirectSyncController.start()'));
      for (final mode in [SyncMode.lanOnly, SyncMode.directConnected]) {
        final fixture = await M03Fixture.open(
          role: DeviceRole.client,
          syncMode: mode,
        );
        final directMode = mode == SyncMode.directConnected;
        try {
          await fixture.store.runtime.updateIdentityDuringSetup(
            fixture.store.runtime.identity.copyWith(
              activeSyncTransport: directMode ? 'direct' : 'lan',
              deviceToken: 'aux011-controlled-grant',
            ),
          );
          await LanSyncSettings(
            host: '127.0.0.1',
            port: 8787,
            secret: 'aux011-local-grant',
            setupComplete: true,
            autoSyncEnabled: true,
            mode: LanSyncDeviceMode.client,
          ).save();
          await DirectSyncSettings(
            apiBaseUrl: 'https://aux011-peer.example.invalid',
            peerDeviceId: fixture.store.runtime.identity.hostDeviceId,
            setupComplete: true,
            autoSyncEnabled: true,
          ).save();
          var lanCalls = 0;
          var directCalls = 0;
          final lan = UnifiedAutoLanSyncController(
            fixture.store,
            syncRunner: (settings, progress) async {
              lanCalls++;
              expect(settings.host, '127.0.0.1');
              return const UnifiedSyncResult(
                ok: true,
                message: 'controlled LAN runner',
              );
            },
          );
          final direct = UnifiedAutoDirectSyncController(
            fixture.store,
            syncRunner: () async {
              directCalls++;
              expect(DirectSyncSettings.load().peerDeviceId, isNotEmpty);
              return const UnifiedSyncResult(
                ok: true,
                message: 'controlled Direct runner',
              );
            },
          );
          expect(
            fixture.store.security.hasPermission(AppPermission.syncManage),
            isTrue,
          );
          await lan.runClientSync();
          await direct.tick();
          final calls = [lanCalls, directCalls];
          expect(calls, directMode ? [0, 1] : [1, 0]);

          final user = fixture.store.security.activeUser!;
          await fixture.store.security.applySessionUser(
            activeUser: user,
            currentRole: 'restricted',
            permissions: <String>{},
            rememberLogin: false,
          );
          expect(
            fixture.store.security.hasPermission(AppPermission.syncManage),
            isFalse,
          );
          Future<List<Map<String, Object?>>> durable() async {
            await LocalDatabaseService.flushPendingWrites();
            final rows = await fixture.database
                .customSelect('SELECT key, value FROM settings ORDER BY key')
                .get();
            final syncRows = await fixture.database
                .customSelect('SELECT * FROM sync_queue ORDER BY id')
                .get();
            return [
              ...rows.map((row) => row.data),
              ...syncRows.map((row) => row.data),
            ];
          }

          final before = await durable();
          final identity = fixture.store.runtime.identity.toJson();
          await lan.start();
          await direct.start();
          await lan.runClientSync();
          await direct.tick();
          await lan.stop();
          direct.stop();
          expect([lanCalls, directCalls], calls);
          expect(fixture.store.runtime.identity.toJson(), identity);
          expect(await durable(), before);
        } finally {
          await fixture.close();
        }
      }
    },
  );
  test(
    'AUX-011 denied Host automatic startup does not settle a pending legacy queue',
    () async {
      final fixture = await M03Fixture.open();
      final now = DateTime.utc(2026, 1, 1);
      final identity = fixture.store.runtime.identity;
      const id = 'aux011-legacy-host-change';
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: id,
          entityType: 'product',
          entityId: 'aux011-legacy-product',
          operation: 'update',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: const {'id': 'aux011-legacy-product'},
          storeId: identity.storeId,
          branchId: identity.branchId,
        ),
      );
      await LocalDatabaseService.upsertSyncQueueItem(
        SyncQueueItem(
          id: '$id-host',
          changeId: id,
          target: 'host',
          status: 'pending',
          attempts: 0,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_changes_v1');
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_queue_v1');
      final user = fixture.store.security.activeUser!;
      await fixture.store.security.applySessionUser(
        activeUser: user,
        currentRole: 'restricted',
        permissions: <String>{},
        rememberLogin: false,
      );
      final lan = UnifiedAutoLanSyncController(fixture.store);
      addTearDown(lan.stop);
      await lan.start();
      final row = await fixture.database
          .customSelect("SELECT status FROM sync_queue WHERE id = '$id-host'")
          .getSingle();
      expect(row.read<String>('status'), 'pending');
      expect(
        fixture.store.sync.queue
            .singleWhere((item) => item.id == '$id-host')
            .status,
        'pending',
      );
      await lan.stop();
    },
  );
}
