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
    'R17-A04-W1-08 AUX-025.physical_reads_writes traces Direct sync SQLite rows',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);

      final now = DateTime.utc(2026, 12, 29, 12);
      const outboundId = 'r17-a04-w1-08-outbound-change';
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: outboundId,
          entityType: 'product',
          entityId: 'r17-a04-w1-08-product',
          operation: 'update',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: const <String, dynamic>{'id': 'r17-a04-w1-08-product'},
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

      const inboundId = 'r17-a04-w1-08-host-customer-event';
      const inboundCustomerId = 'r17-a04-w1-08-host-customer';
      final inboundHostChange = SyncChange(
        id: inboundId,
        entityType: 'customer',
        entityId: inboundCustomerId,
        operation: 'create',
        deviceId: 'DV-R17-A04-W1-08-HOST',
        storeId: fixture.store.runtime.identity.storeId,
        branchId: fixture.store.runtime.identity.branchId,
        storeEpoch: fixture.store.runtime.identity.storeEpoch,
        sequence: 1,
        createdAt: now.add(const Duration(seconds: 1)),
        payload: <String, dynamic>{
          'id': inboundCustomerId,
          'name': 'R17 Direct physical customer',
          'phone': '+1-555-0188',
          'address': 'Host persisted address',
          'createdAt': now.toIso8601String(),
          'updatedAt': now.add(const Duration(seconds: 1)).toIso8601String(),
          'deviceId': 'DV-R17-A04-W1-08-HOST',
          'syncStatus': 'synced',
          'storeId': fixture.store.runtime.identity.storeId,
          'branchId': fixture.store.runtime.identity.branchId,
          'version': 1,
        },
      );

      var peerCalls = 0;
      final controller = UnifiedAutoDirectSyncController(
        fixture.store,
        syncRunner: () async {
          peerCalls++;
          final pendingBefore = await fixture.database.customSelect(
            'SELECT status FROM sync_queue WHERE change_id = ?',
            variables: <Variable<Object>>[Variable<String>(outboundId)],
          ).getSingle();
          expect(pendingBefore.read<String>('status'), 'pending');

          await fixture.store.sync.markPushInProgress(<String>[outboundId]);
          await fixture.store.sync.markAcknowledged(<String>[outboundId]);
          await fixture.store.sync.applyRemoteChanges(
            <SyncChange>[inboundHostChange],
            markAppliedAsSynced: true,
          );
          return const UnifiedSyncResult(
            ok: true,
            message: 'controlled Direct peer read/write completed',
            pushed: 1,
            pulled: 1,
          );
        },
      );

      await controller.tick();

      // Independent SQLite reads cover queue status, event completion, pending
      // outbox removal, and the Customer row written by the inbound peer event.
      final queue = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(outboundId)],
      ).getSingle();
      final event = await fixture.database.customSelect(
        'SELECT is_synced FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(outboundId)],
      ).getSingle();
      final pending = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes WHERE event_id = ?',
        variables: <Variable<Object>>[Variable<String>(outboundId)],
      ).getSingle();
      final customers = await BusinessSqliteStore.queryCustomers(
        fixture.database,
        query: 'R17 Direct physical customer',
      );

      expect(peerCalls, 1);
      expect(queue.read<String>('status'), 'synced');
      expect(event.read<int>('is_synced'), 1);
      expect(pending.read<int>('row_count'), 0);
      expect(customers.items.single.id, inboundCustomerId);
    },
  );
}
