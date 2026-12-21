import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

class _InMemoryHostPeer extends LanSyncService {
  _InMemoryHostPeer(super.store);

  final List<SyncChange> acceptedClientChanges = <SyncChange>[];
  final List<SyncChange> authoritativeChanges = <SyncChange>[];
  int pushCalls = 0;
  int pullCalls = 0;

  @override
  Future<LanSyncResult> pushPendingOnly(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    pushCalls += 1;
    final submitted = store.sync.pendingChangesForTarget(
      'host',
      readyOnly: false,
    );
    acceptedClientChanges.addAll(submitted);
    await store.sync.markAcknowledged(submitted.map((change) => change.id));
    return const LanSyncResult(ok: true, message: 'host accepted client batch');
  }

  @override
  Future<LanSyncResult> pullChangesOnly(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    pullCalls += 1;
    await store.sync.applyRemoteChanges(
      authoritativeChanges,
      markAppliedAsSynced: true,
    );
    return const LanSyncResult(ok: true, message: 'client applied host batch');
  }

  @override
  Future<void> compactAfterSuccessfulSync() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await LocalDatabaseService.flushPendingWrites();
    LocalDatabaseService.clearInMemoryStoreForTesting();
  });

  test(
    'LAN peer roundtrip accepts a client command and applies host authority',
    () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final identity = AppIdentity.defaults(
        deviceId: 'DV-AUDIT-PEER',
        platform: AppPlatformType.web,
      ).copyWith(
        storeId: 'ST-AUDIT-PEER',
        branchId: 'BR-AUDIT-PEER',
        deviceId: 'DV-AUDIT-CLIENT',
        deviceName: 'Audit Client',
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
        activeSyncTransport: 'lan',
        deviceToken: 'audit-peer-token',
        storeEpoch: 2,
      );
      LocalDatabaseService.useInMemoryStoreForTesting(<String, String>{
        'app_identity_v1': jsonEncode(identity.toJson()),
        'sync_changes_v1': '[]',
        'sync_queue_v1': '[]',
        'sync_sequence_v1': '0',
      });
      final client = AppStore();
      addTearDown(client.dispose);
      await client.runtime.initialize();

      final now = DateTime.utc(2026, 8, 5, 12);
      const draftId = 'audit-peer-client-product-command';
      final draft = SyncChange(
        id: draftId,
        entityType: 'product',
        entityId: 'audit-peer-product',
        operation: 'create',
        deviceId: identity.deviceId,
        storeId: identity.storeId,
        branchId: identity.branchId,
        storeEpoch: identity.storeEpoch,
        createdAt: now,
        payload: <String, dynamic>{
          'id': 'audit-peer-product',
          'name': 'Client draft product',
          'code': 'AUD-PEER-1',
          'createdAt': now.toIso8601String(),
          'updatedAt': now.toIso8601String(),
        },
      );
      await client.sync.applyRemoteChanges(<SyncChange>[draft]);
      await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
        'sync_queue_v1',
        <Map<String, dynamic>>[
          SyncQueueItem(
            id: '$draftId-host',
            changeId: draftId,
            target: 'host',
            status: 'pending',
            attempts: 0,
            createdAt: now,
            updatedAt: now,
          ).toJson(),
        ],
      );
      await client.runtime.refreshAfterDatabaseChange('sync_queue_v1');

      final hostPeer = _InMemoryHostPeer(client);
      hostPeer.authoritativeChanges.add(
        SyncChange(
          id: 'audit-peer-host-customer-event',
          entityType: 'customer',
          entityId: 'audit-peer-host-customer',
          operation: 'create',
          deviceId: 'DV-AUDIT-HOST',
          storeId: identity.storeId,
          branchId: identity.branchId,
          storeEpoch: identity.storeEpoch,
          sequence: 1,
          createdAt: now.add(const Duration(seconds: 1)),
          payload: <String, dynamic>{
            'id': 'audit-peer-host-customer',
            'name': 'Host customer event',
            'phone': '',
            'address': '',
            'createdAt': now.toIso8601String(),
            'updatedAt': now.toIso8601String(),
            'storeId': identity.storeId,
            'branchId': identity.branchId,
            'version': 1,
          },
        ),
      );
      final adapter = LanSyncTransportAdapter(
        service: hostPeer,
        settings: const LanSyncSettings(
          host: 'in-memory-host-peer',
          port: 8787,
          autoSyncEnabled: true,
          hostModeEnabled: false,
          setupComplete: true,
          mode: LanSyncDeviceMode.client,
          secret: 'peer-token',
        ),
      );

      final result = await adapter.syncNow();

      expect(result.ok, isTrue);
      expect(hostPeer.pushCalls, 1);
      expect(hostPeer.pullCalls, 1);
      expect(
        hostPeer.acceptedClientChanges.map((change) => change.id),
        contains(draftId),
      );
      expect(
        client.sync.changes.singleWhere((change) => change.id == draftId)
            .isSynced,
        isTrue,
      );
      expect(
        client.sync.queue.singleWhere((item) => item.changeId == draftId).status,
        'synced',
      );
      expect(
        client.commerce.customers
            .any((customer) => customer.id == 'audit-peer-host-customer'),
        isTrue,
      );
    },
  );
}
