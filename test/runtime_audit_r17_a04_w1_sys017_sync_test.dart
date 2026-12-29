import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/unified_sync_core_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await LocalDatabaseService.flushPendingWrites();
    await LocalDatabaseService.resetForTesting();
  });

  test(
    'R17-A04-W1-14 SYS-017.sync scheduled LAN retry survives lost ACK and Host restart',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('r17-a04-w1-14-host-');
      addTearDown(() => directory.delete(recursive: true));
      final hostFile = File('${directory.path}/host.sqlite');
      final hostSeed = await M03Fixture.open(
        file: hostFile,
        role: DeviceRole.host,
        syncMode: SyncMode.lanOnly,
      );
      final hostIdentity = hostSeed.store.runtime.identity;
      await hostSeed.close();

      final client = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      addTearDown(client.close);

      var hostDatabase = VentioDriftDatabase(NativeDatabase(hostFile));
      await hostDatabase.initializeFoundation();
      await SyncSqliteStore.markSyncMigrationCompleted(hostDatabase);
      await LocalDatabaseService.useSqliteDatabaseForTesting(hostDatabase);
      var hostStore = AppStore();
      await hostStore.runtime.initialize();
      var hostCore = UnifiedSyncCoreService(hostStore.sync);

      await LocalDatabaseService.useSqliteDatabaseForTesting(client.database);
      await client.store.runtime.updateIdentityDuringSetup(
        client.store.runtime.identity.copyWith(
          storeId: hostIdentity.storeId,
          branchId: hostIdentity.branchId,
          storeEpoch: hostIdentity.storeEpoch,
          hostDeviceId: hostIdentity.deviceId,
          deviceToken: 'r17-a04-w1-14-client-token',
        ),
      );
      const settings = LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: true,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'r17-a04-w1-14-client-token',
      );
      await settings.save();

      const commandId = 'r17-a04-w1-14-client-customer-command';
      const customerId = 'r17-a04-w1-14-client-customer';
      final now = DateTime.utc(2026, 12, 29, 12, 14);
      final command = SyncChange(
        id: commandId,
        entityType: 'customer',
        entityId: customerId,
        operation: 'create',
        deviceId: client.store.sync.deviceId,
        storeId: hostIdentity.storeId,
        branchId: hostIdentity.branchId,
        storeEpoch: hostIdentity.storeEpoch,
        sequence: 14,
        createdAt: now,
        payload: <String, dynamic>{
          'id': customerId,
          'name': 'R17 durable LAN retry customer',
          'phone': '+1-555-0114',
          'address': 'Host receipt survives restart',
          'createdAt': now.toIso8601String(),
          'updatedAt': now.toIso8601String(),
          'deviceId': client.store.sync.deviceId,
          'syncStatus': 'pending',
          'storeId': hostIdentity.storeId,
          'branchId': hostIdentity.branchId,
          'version': 1,
        },
      );
      final hostCustomerEvent = SyncChange(
        id: 'r17-a04-w1-14-host-customer-event',
        entityType: 'customer',
        entityId: 'r17-a04-w1-14-host-customer',
        operation: 'create',
        deviceId: hostIdentity.deviceId,
        storeId: hostIdentity.storeId,
        branchId: hostIdentity.branchId,
        storeEpoch: hostIdentity.storeEpoch,
        sequence: 15,
        createdAt: now.add(const Duration(seconds: 1)),
        payload: <String, dynamic>{
          'id': 'r17-a04-w1-14-host-customer',
          'name': 'R17 Host receiver pull customer',
          'phone': '+1-555-0115',
          'address': 'Host to Client event',
          'createdAt': now.add(const Duration(seconds: 1)).toIso8601String(),
          'updatedAt': now.add(const Duration(seconds: 1)).toIso8601String(),
          'deviceId': hostIdentity.deviceId,
          'syncStatus': 'synced',
          'storeId': hostIdentity.storeId,
          'branchId': hostIdentity.branchId,
          'version': 1,
        },
      );
      await LocalDatabaseService.upsertSyncChange(command);
      await LocalDatabaseService.upsertSyncQueueItem(
        SyncQueueItem(
          id: '$commandId-host',
          changeId: commandId,
          target: 'host',
          status: 'failed',
          attempts: 1,
          lastError: 'previous automatic attempt lost its response',
          nextRetryAt: now.subtract(const Duration(minutes: 1)),
          createdAt: now,
          updatedAt: now,
        ),
      );
      await client.store.runtime.refreshAfterDatabaseChange('sync_changes_v1');
      await client.store.runtime.refreshAfterDatabaseChange('sync_queue_v1');

      final acceptedIds = <String>[];
      final rejectedUnauthorizedPaths = <String>[];
      final requestScopes = <String>[];
      var loseFirstAck = true;
      var pushCount = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.headers.contentType = ContentType.json;
        final deviceId = request.headers.value('x-device-id') ?? '';
        final token = request.headers.value('x-device-token') ?? '';
        if (deviceId != client.store.sync.deviceId ||
            token != 'r17-a04-w1-14-client-token') {
          rejectedUnauthorizedPaths.add(request.uri.path);
          request.response.statusCode = HttpStatus.unauthorized;
          request.response.write('{"ok":false,"error":"unauthorized"}');
          await request.response.close();
          return;
        }

        if (request.method == 'POST' && request.uri.path == '/changes/push') {
          final body = jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
          requestScopes.add('${body['storeId']}|${body['branchId']}');
          if (body['storeId'] != hostIdentity.storeId ||
              body['branchId'] != hostIdentity.branchId) {
            request.response.statusCode = HttpStatus.forbidden;
            request.response.write('{"ok":false,"error":"scope mismatch"}');
            await request.response.close();
            return;
          }
          pushCount++;
          final changes = (body['changes'] as List<dynamic>)
              .map((value) => SyncChange.fromJson(
                    Map<String, dynamic>.from(value as Map),
                  ))
              .toList();
          await LocalDatabaseService.useSqliteDatabaseForTesting(hostDatabase);
          try {
            final accepted = await hostCore.acceptClientChangesOnHost(
              changes,
              mirrorToDirect: false,
            );
            acceptedIds.addAll(accepted.ackIds);
            if (pushCount == 1) {
              await hostStore.sync.applyRemoteChanges(
                <SyncChange>[hostCustomerEvent],
                markAppliedAsSynced: true,
              );
            }
            if (loseFirstAck) {
              loseFirstAck = false;
              request.response.statusCode = HttpStatus.serviceUnavailable;
              request.response.write('{"ok":false,"error":"ACK response lost"}');
            } else {
              request.response.write(jsonEncode(<String, Object?>{
                'ok': true,
                'ackIds': accepted.ackIds,
                'rejected': <Object?>[],
              }));
            }
          } finally {
            await LocalDatabaseService.useSqliteDatabaseForTesting(client.database);
          }
          await request.response.close();
          return;
        }
        if (request.method == 'GET' && request.uri.path == '/changes/pull') {
          request.response.write(jsonEncode(<String, Object?>{
            'changes': <Map<String, dynamic>>[hostCustomerEvent.toJson()],
            'generatedAt': DateTime.utc(2026, 12, 29, 12, 15).toIso8601String(),
            'generatedSequence': 0,
          }));
          await request.response.close();
          return;
        }
        if (request.method == 'POST' && request.uri.path == '/changes/ack') {
          await utf8.decoder.bind(request).join();
          request.response.write('{"ok":true}');
          await request.response.close();
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        request.response.write('{"ok":false,"error":"not found"}');
        await request.response.close();
      });

      final service = LanSyncService(client.store);
      final controller = UnifiedAutoLanSyncController(
        client.store,
        syncRunner: (settings, onProgress) => LanSyncTransportAdapter(
          service: service,
          settings: settings.copyWith(port: server.port),
        ).syncNow(onProgress: onProgress),
      );
      await controller.runScheduledSync();
      final clientAfterLostAck = await client.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(commandId)],
      ).getSingle();
      expect(clientAfterLostAck.read<String>('status'), 'failed');
      expect(acceptedIds, <String>[commandId]);

      await LocalDatabaseService.useSqliteDatabaseForTesting(hostDatabase);
      hostStore.dispose();
      await hostDatabase.close();
      hostDatabase = VentioDriftDatabase(NativeDatabase(hostFile));
      await hostDatabase.initializeFoundation();
      await SyncSqliteStore.markSyncMigrationCompleted(hostDatabase);
      await LocalDatabaseService.useSqliteDatabaseForTesting(hostDatabase);
      hostStore = AppStore();
      await hostStore.runtime.initialize();
      hostCore = UnifiedSyncCoreService(hostStore.sync);
      await LocalDatabaseService.useSqliteDatabaseForTesting(client.database);

      await controller.runScheduledSync();
      final clientQueue = await client.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(commandId)],
      ).getSingle();
      final clientEvent = await client.database.customSelect(
        'SELECT is_synced FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(commandId)],
      ).getSingle();
      await LocalDatabaseService.useSqliteDatabaseForTesting(hostDatabase);
      final hostEvent = await hostDatabase.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(commandId)],
      ).getSingle();
      final hostCustomer = await BusinessSqliteStore.queryCustomers(
        hostDatabase,
        query: 'R17 durable LAN retry customer',
      );

      expect(pushCount, 2);
      expect(acceptedIds, <String>[commandId, commandId]);
      expect(rejectedUnauthorizedPaths, isEmpty);
      expect(requestScopes, <String>[
        '${hostIdentity.storeId}|${hostIdentity.branchId}',
        '${hostIdentity.storeId}|${hostIdentity.branchId}',
      ]);
      expect(clientQueue.read<String>('status'), 'synced');
      expect(clientEvent.read<int>('is_synced'), 1);
      expect(hostEvent.read<int>('row_count'), 1);
      expect(hostCustomer.items.single.id, customerId);
      await LocalDatabaseService.useSqliteDatabaseForTesting(client.database);
      final clientCustomer = await BusinessSqliteStore.queryCustomers(
        client.database,
        query: 'R17 Host receiver pull customer',
      );
      expect(clientCustomer.items.single.id, 'r17-a04-w1-14-host-customer');

      await LocalDatabaseService.useSqliteDatabaseForTesting(hostDatabase);
      hostStore.dispose();
      await hostDatabase.close();
    },
  );
}
