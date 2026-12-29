import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/sync_unified/sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A04-W1-05 AUX-025.cross_module Direct peer events reach Customer storage',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);

      final now = DateTime.utc(2026, 12, 29, 12);
      const outboundId = 'r17-a04-w1-05-client-command';
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: outboundId,
          entityType: 'product',
          entityId: 'r17-a04-w1-05-product',
          operation: 'update',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: const <String, dynamic>{'id': 'r17-a04-w1-05-product'},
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
          status: 'pending',
          attempts: 0,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_changes_v1');
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_queue_v1');

      const customerId = 'r17-a04-w1-05-host-customer';
      final hostCustomer = SyncChange(
        id: 'r17-a04-w1-05-host-event',
        entityType: 'customer',
        entityId: customerId,
        operation: 'create',
        deviceId: 'DV-R17-A04-W1-05-HOST',
        storeId: fixture.store.runtime.identity.storeId,
        branchId: fixture.store.runtime.identity.branchId,
        storeEpoch: fixture.store.runtime.identity.storeEpoch,
        sequence: 1,
        createdAt: now.add(const Duration(seconds: 1)),
        payload: <String, dynamic>{
          'id': customerId,
          'name': 'R17 Host peer customer',
          'phone': '+1-555-0175',
          'address': 'Peer address',
          'createdAt': now.toIso8601String(),
          'updatedAt': now.add(const Duration(seconds: 1)).toIso8601String(),
          'deviceId': 'DV-R17-A04-W1-05-HOST',
          'syncStatus': 'synced',
          'storeId': fixture.store.runtime.identity.storeId,
          'branchId': fixture.store.runtime.identity.branchId,
          'version': 1,
        },
      );

      var peerRequests = 0;
      final peerReceivedIds = <String>[];
      final controller = UnifiedAutoDirectSyncController(
        fixture.store,
        syncRunner: () async {
          peerRequests++;
          final submitted = fixture.store.sync.pendingChangesForTarget(
            'host',
            readyOnly: false,
          );
          peerReceivedIds.addAll(submitted.map((change) => change.id));
          await fixture.store.sync.markPushInProgress(
            submitted.map((change) => change.id),
          );
          // Controlled Direct peer accepts the Client command and returns an
          // authoritative Host event to the app's sync receiver.
          await fixture.store.sync.markAcknowledged(peerReceivedIds);
          await fixture.store.sync.applyRemoteChanges(
            <SyncChange>[hostCustomer],
            markAppliedAsSynced: true,
          );
          return UnifiedSyncResult(
            ok: true,
            message: 'controlled Direct peer accepted and returned Host event',
            pushed: peerReceivedIds.length,
            pulled: 1,
          );
        },
      );

      await controller.tick();

      expect(peerRequests, 1);
      expect(peerReceivedIds, <String>[outboundId]);
      expect(
        fixture.store.commerce.customers.any((item) => item.id == customerId),
        isTrue,
      );
      final durableCustomer = await BusinessSqliteStore.queryCustomers(
        fixture.database,
        query: 'R17 Host peer customer',
      );
      expect(durableCustomer.items.single.id, customerId);

      final queueRow = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(outboundId)],
      ).getSingle();
      final inboundEvent = await fixture.database.customSelect(
        'SELECT is_synced FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('r17-a04-w1-05-host-event'),
        ],
      ).getSingle();
      expect(queueRow.read<String>('status'), 'synced');
      expect(inboundEvent.read<int>('is_synced'), 1);
    },
  );
}
