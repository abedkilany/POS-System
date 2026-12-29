import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

class _PhysicalIoHostPeer extends LanSyncService {
  _PhysicalIoHostPeer(super.store, this.database);

  final VentioDriftDatabase database;

  final queueStatesObservedByPeer = <String>[];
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
    final submitted = store.sync.pendingChangesForTarget(
      'host',
      readyOnly: false,
    );
    final ids = submitted.map((change) => change.id).toList();
    await store.sync.markPushInProgress(ids);
    final inProgress = await database.customSelect(
      'SELECT status FROM sync_queue WHERE change_id = ?',
      variables: <Variable<Object>>[Variable<String>(ids.single)],
    ).getSingle();
    queueStatesObservedByPeer.add(inProgress.read<String>('status'));

    // A controlled Host accepts the command and the Client durably records
    // that ACK before asking the Host for changes.
    await store.sync.markAcknowledged(ids);
    final synced = await database.customSelect(
      'SELECT status FROM sync_queue WHERE change_id = ?',
      variables: <Variable<Object>>[Variable<String>(ids.single)],
    ).getSingle();
    queueStatesObservedByPeer.add(synced.read<String>('status'));
    return const LanSyncResult(ok: true, message: 'Host accepted Client command');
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
        id: 'r17-a04-w1-13-host-customer-event',
        entityType: 'customer',
        entityId: 'r17-a04-w1-13-host-customer',
        operation: 'create',
        deviceId: 'DV-R17-A04-W1-13-HOST',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        storeEpoch: store.runtime.identity.storeEpoch,
        sequence: 1,
        createdAt: DateTime.utc(2026, 12, 29, 12, 13),
        payload: <String, dynamic>{
          'id': 'r17-a04-w1-13-host-customer',
          'name': 'R17 physical IO Host customer',
          'phone': '+1-555-0113',
          'address': 'SQLite readback',
          'createdAt': '2026-12-29T12:13:00.000Z',
          'updatedAt': '2026-12-29T12:13:00.000Z',
          'deviceId': 'DV-R17-A04-W1-13-HOST',
          'syncStatus': 'synced',
          'storeId': store.runtime.identity.storeId,
          'branchId': store.runtime.identity.branchId,
          'version': 1,
        },
      ),
    ], markAppliedAsSynced: true);
    return const LanSyncResult(ok: true, message: 'Host Customer applied');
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
    'R17-A04-W1-13 SYS-017.physical_reads_writes reads automatic retry effects from SQLite',
    () async {
      final controllerSource = readDartLibrarySource(
        'lib/core/sync_unified/unified_auto_sync_controller.dart',
      );
      final scheduled = extractDartMethodSource(
        controllerSource,
        'Future<void> runScheduledSync()',
      );
      expect(scheduled, contains('await _recoverClientSyncQueue(store)'));
      expect(scheduled, contains('await runClientSync()'));

      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      addTearDown(fixture.close);
      const settings = LanSyncSettings(
        host: 'r17-a04-w1-13-host',
        port: 8787,
        autoSyncEnabled: true,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'r17-a04-w1-13-secret',
      );
      await settings.save();

      const outboundId = 'r17-a04-w1-13-retried-client-command';
      final now = DateTime.utc(2026, 12, 29, 12);
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: outboundId,
          entityType: 'product',
          entityId: 'r17-a04-w1-13-product',
          operation: 'update',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: const <String, dynamic>{'id': 'r17-a04-w1-13-product'},
          storeId: fixture.store.runtime.identity.storeId,
          branchId: fixture.store.runtime.identity.branchId,
          storeEpoch: fixture.store.runtime.identity.storeEpoch,
        ),
      );
      await LocalDatabaseService.upsertSyncQueueItem(
        SyncQueueItem(
          id: '$outboundId-host',
          changeId: outboundId,
          target: 'host',
          status: 'failed',
          attempts: 1,
          lastError: 'previous automatic attempt failed',
          nextRetryAt: now.subtract(const Duration(minutes: 1)),
          createdAt: now,
          updatedAt: now,
        ),
      );
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_changes_v1');
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_queue_v1');

      final peer = _PhysicalIoHostPeer(fixture.store, fixture.database);
      final controller = UnifiedAutoLanSyncController(
        fixture.store,
        syncRunner: (settings, onProgress) => LanSyncTransportAdapter(
          service: peer,
          settings: settings,
        ).syncNow(onProgress: onProgress),
      );
      await controller.runScheduledSync();

      final queue = await fixture.database.customSelect(
        'SELECT status, attempts, last_error FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(outboundId)],
      ).getSingle();
      final event = await fixture.database.customSelect(
        'SELECT is_synced FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('r17-a04-w1-13-host-customer-event'),
        ],
      ).getSingle();
      final pendingRows = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes WHERE event_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('r17-a04-w1-13-host-customer-event'),
        ],
      ).getSingle();
      final customerReadback = await BusinessSqliteStore.queryCustomers(
        fixture.database,
        query: 'R17 physical IO Host customer',
      );

      expect(peer.pushes, 1);
      expect(peer.pulls, 1);
      expect(peer.queueStatesObservedByPeer, <String>['inProgress', 'synced']);
      expect(queue.read<String>('status'), 'synced');
      expect(queue.read<String>('last_error'), isEmpty);
      expect(event.read<int>('is_synced'), 1);
      expect(pendingRows.read<int>('row_count'), 0);
      expect(customerReadback.items.single.id, 'r17-a04-w1-13-host-customer');
    },
  );
}
