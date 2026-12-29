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
import 'helpers/dart_library_source.dart';

class _RetryHostPeer extends LanSyncService {
  _RetryHostPeer(super.store);

  final receivedIds = <String>[];
  var pushes = 0;
  var pulls = 0;

  @override
  Future<LanSyncResult> pushPendingOnly(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    pushes++;
    final changes = store.sync.pendingChangesForTarget(
      'host',
      readyOnly: false,
    );
    receivedIds.addAll(changes.map((change) => change.id));
    await store.sync.markPushInProgress(receivedIds);
    await store.sync.markAcknowledged(receivedIds);
    return const LanSyncResult(ok: true, message: 'Host accepted recovered retry');
  }

  @override
  Future<LanSyncResult> pullChangesOnly(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    pulls++;
    await store.sync.applyRemoteChanges(<SyncChange>[
      SyncChange(
        id: 'r17-a04-w1-11-host-customer-event',
        entityType: 'customer',
        entityId: 'r17-a04-w1-11-host-customer',
        operation: 'create',
        deviceId: 'DV-R17-A04-W1-11-HOST',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        storeEpoch: store.runtime.identity.storeEpoch,
        sequence: 1,
        createdAt: DateTime.utc(2026, 12, 29, 12, 1),
        payload: <String, dynamic>{
          'id': 'r17-a04-w1-11-host-customer',
          'name': 'R17 automatic retry Host customer',
          'phone': '+1-555-0111',
          'address': 'Automatic retry peer',
          'createdAt': '2026-12-29T12:01:00.000Z',
          'updatedAt': '2026-12-29T12:01:00.000Z',
          'deviceId': 'DV-R17-A04-W1-11-HOST',
          'syncStatus': 'synced',
          'storeId': store.runtime.identity.storeId,
          'branchId': store.runtime.identity.branchId,
          'version': 1,
        },
      ),
    ], markAppliedAsSynced: true);
    return const LanSyncResult(ok: true, message: 'Host customer applied');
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
    'R17-A04-W1-11 SYS-017.cross_module automatic retry reaches Customer storage',
    () async {
      final source = readDartLibrarySource(
        'lib/core/sync_unified/unified_auto_sync_controller.dart',
      );
      final scheduled = extractDartMethodSource(source, 'Future<void> runScheduledSync()');
      expect(scheduled, contains('await _recoverClientSyncQueue(store)'));
      expect(scheduled, contains('await runClientSync()'));
      expect(
        scheduled.indexOf('await _recoverClientSyncQueue(store)'),
        lessThan(scheduled.indexOf('await runClientSync()')),
      );

      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      addTearDown(fixture.close);

      const settings = LanSyncSettings(
        host: 'r17-a04-w1-11-host',
        port: 8787,
        autoSyncEnabled: true,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'r17-a04-w1-11-secret',
      );
      await settings.save();

      const changeId = 'r17-a04-w1-11-failed-client-command';
      final now = DateTime.utc(2026, 12, 29, 12);
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: changeId,
          entityType: 'product',
          entityId: 'r17-a04-w1-11-product',
          operation: 'update',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: const <String, dynamic>{'id': 'r17-a04-w1-11-product'},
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

      final peer = _RetryHostPeer(fixture.store);
      final controller = UnifiedAutoLanSyncController(
        fixture.store,
        syncRunner: (settings, onProgress) => LanSyncTransportAdapter(
          service: peer,
          settings: settings,
        ).syncNow(onProgress: onProgress),
      );
      await controller.runScheduledSync();

      expect(peer.pushes, 1);
      expect(peer.pulls, 1);
      expect(peer.receivedIds, <String>[changeId]);
      expect(
        fixture.store.commerce.customers
            .where((customer) => customer.id == 'r17-a04-w1-11-host-customer')
            .single
            .name,
        'R17 automatic retry Host customer',
      );
      final durableCustomer = await BusinessSqliteStore.queryCustomers(
        fixture.database,
        query: 'R17 automatic retry Host customer',
      );
      expect(durableCustomer.items.single.id, 'r17-a04-w1-11-host-customer');
      final queue = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final event = await fixture.database.customSelect(
        'SELECT is_synced FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('r17-a04-w1-11-host-customer-event'),
        ],
      ).getSingle();
      expect(queue.read<String>('status'), 'synced');
      expect(event.read<int>('is_synced'), 1);
    },
  );
}
