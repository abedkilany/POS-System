import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/core/sync_unified/sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A04-W1-09 AUX-025.retry_idempotency Direct replay keeps one durable Host effect',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('r17-a04-w1-09-peer-');
      addTearDown(() => directory.delete(recursive: true));
      final hostFile = File('${directory.path}/host.sqlite');
      final hostSeed = await M03Fixture.open(
        file: hostFile,
        role: DeviceRole.host,
        syncMode: SyncMode.directConnected,
      );
      await hostSeed.close();

      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);

      final hostDatabase = VentioDriftDatabase(NativeDatabase(hostFile));
      await hostDatabase.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(hostDatabase);
      final hostStore = AppStore();
      await hostStore.runtime.initialize();
      final hostEndpoint = DirectHostSyncEndpoint(hostStore);
      await LocalDatabaseService.useSqliteDatabaseForTesting(fixture.database);
      addTearDown(() async {
        hostStore.dispose();
        await hostDatabase.close();
      });

      final now = DateTime.utc(2026, 12, 29, 12);
      const changeId = 'r17-a04-w1-09-stable-direct-command';
      const customerId = 'r17-a04-w1-09-host-customer';
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: changeId,
          entityType: 'customer',
          entityId: customerId,
          operation: 'create',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: <String, dynamic>{
            'id': customerId,
            'name': 'R17 stable Direct customer',
            'phone': '+1-555-0199',
            'address': 'Stable peer command',
            'createdAt': now.toIso8601String(),
            'updatedAt': now.toIso8601String(),
            'deviceId': fixture.store.sync.deviceId,
            'syncStatus': 'pending',
            'storeId': fixture.store.runtime.identity.storeId,
            'branchId': fixture.store.runtime.identity.branchId,
            'version': 1,
          },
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

      Future<Map<String, dynamic>> hostPush(
        List<SyncChange> changes,
      ) async {
        await LocalDatabaseService.useSqliteDatabaseForTesting(hostDatabase);
        try {
          return await hostEndpoint.handleRequest('direct_client_push', {
            'deviceId': fixture.store.sync.deviceId,
            'deviceName': fixture.store.runtime.identity.deviceName,
            'sequence': 0,
            'changes': changes.map((change) => change.toJson()).toList(),
          });
        } finally {
          await LocalDatabaseService.useSqliteDatabaseForTesting(
            fixture.database,
          );
        }
      }

      var peerCalls = 0;
      final receivedIds = <String>[];
      final hostAckIds = <List<String>>[];
      final controller = UnifiedAutoDirectSyncController(
        fixture.store,
        syncRunner: () async {
          peerCalls++;
          final submitted = fixture.store.sync.pendingChangesForTarget(
            'host',
            readyOnly: false,
          );
          final commandIds = submitted.map((change) => change.id).toList();
          receivedIds.addAll(commandIds);
          await fixture.store.sync.markPushInProgress(commandIds);

          final response = await hostPush(submitted);
          final ackIds = (response['ackIds'] as List<dynamic>)
              .map((id) => id.toString())
              .toList();
          hostAckIds.add(ackIds);
          if (peerCalls == 1) {
            // The Host committed and returned its ACK, but the first response
            // is lost before the Client persists it.
            await fixture.store.sync.markFailed(commandIds, 'Direct ACK lost');
            return const UnifiedSyncResult(
              ok: false,
              message: 'Host accepted command; first Direct ACK lost',
            );
          }
          await fixture.store.sync.markAcknowledged(ackIds);
          return UnifiedSyncResult(
            ok: true,
            message: 'Host replay returned the existing command receipt',
            pushed: ackIds.length,
          );
        },
      );

      await controller.tick();
      final clientAfterLostAck = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(clientAfterLostAck.read<String>('status'), 'failed');

      await fixture.store.sync.retryFailed(target: 'host');
      await controller.tick();

      final clientQueue = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final clientEvent = await fixture.database.customSelect(
        'SELECT is_synced FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final hostEvents = await hostDatabase.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final hostCustomer = await BusinessSqliteStore.queryCustomers(
        hostDatabase,
        query: 'R17 stable Direct customer',
      );

      expect(peerCalls, 2);
      expect(receivedIds, <String>[changeId, changeId]);
      expect(hostAckIds, <List<String>>[
        <String>[changeId],
        <String>[changeId],
      ]);
      expect(hostEvents.read<int>('row_count'), 1);
      expect(hostCustomer.items.single.id, customerId);
      expect(clientQueue.read<String>('status'), 'synced');
      expect(clientEvent.read<int>('is_synced'), 1);
    },
  );
}
