import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

const _clientIdentity = <String, dynamic>{
  'storeId': 'ST-AUDIT-R43',
  'branchId': 'BR-AUDIT',
  'deviceId': 'DV-AUDIT-CLIENT',
  'deviceName': 'Audit Client',
  'platform': 'web',
  'deviceRole': 'client',
  'appRole': 'store',
  'syncMode': 'directConnected',
  'hostDeviceId': 'DV-AUDIT-HOST',
  'controlPlaneTenantId': '',
  'deviceToken': 'audit-client-token',
  'storeEpoch': 2,
  'recoveryKey': 'AUDIT-RECOVERY-KEY',
  'activeSyncTransport': 'direct',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await LocalDatabaseService.flushPendingWrites();
    LocalDatabaseService.clearInMemoryStoreForTesting();
  });

  test(
    'client host-snapshot replacement keeps a pending local command queued (R43)',
    () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      LocalDatabaseService.useInMemoryStoreForTesting(<String, String>{
        'app_identity_v1': jsonEncode(_clientIdentity),
        'sync_sequence_v1': '0',
      });
      final store = AppStore();
      addTearDown(store.dispose);
      await store.runtime.initialize();
      await store.sync.ensureLoaded();

      final now = DateTime.utc(2026, 8, 4, 12);
      const localChangeId = 'audit-r43-client-product-command';
      final localChange = SyncChange(
        id: localChangeId,
        entityType: 'product',
        entityId: 'audit-r43-client-product',
        operation: 'create',
        deviceId: 'DV-AUDIT-CLIENT',
        storeId: 'ST-AUDIT-R43',
        branchId: 'BR-AUDIT',
        storeEpoch: 2,
        createdAt: now,
        payload: <String, dynamic>{
          'id': 'audit-r43-client-product',
          'name': 'Unsent client product',
          'code': 'AUD-R43-UNSENT',
          'createdAt': now.toIso8601String(),
          'updatedAt': now.toIso8601String(),
        },
      );
      await store.sync.applyRemoteChanges(<SyncChange>[localChange]);
      await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
        'sync_queue_v1',
        <Map<String, dynamic>>[
          SyncQueueItem(
            id: '$localChangeId-host',
            changeId: localChangeId,
            target: 'host',
            status: 'pending',
            attempts: 0,
            createdAt: now,
            updatedAt: now,
          ).toJson(),
        ],
      );
      await store.runtime.refreshAfterDatabaseChange('sync_queue_v1');

      await store.sync.applyRemoteChanges(<SyncChange>[
        SyncChange(
          id: 'audit-r43-host-snapshot',
          entityType: 'system',
          entityId: 'DV-AUDIT-HOST',
          operation: 'restore_snapshot',
          deviceId: 'DV-AUDIT-HOST',
          storeId: 'ST-AUDIT-R43',
          branchId: 'BR-AUDIT',
          storeEpoch: 2,
          sequence: 1,
          createdAt: now.add(const Duration(seconds: 1)),
          payload: <String, dynamic>{
            'products': <dynamic>[],
            'customers': <dynamic>[],
            'sales': <dynamic>[],
            'purchases': <dynamic>[],
            'warehouses': <dynamic>[],
            'stockMovements': <dynamic>[],
          },
        ),
      ]);

      final localChangeAfterSnapshot =
          store.sync.changes.singleWhere((item) => item.id == localChangeId);
      expect(store.sync.queue.map((item) => item.changeId), contains(localChangeId));
      expect(localChangeAfterSnapshot.isSynced, isFalse);
      expect(store.sync.pendingChangesForTarget('host'), contains(localChangeAfterSnapshot));
    },
  );
}
