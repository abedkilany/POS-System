import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/authenticated_peer_session.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _R17LoopbackPeerSession implements SecurePeerSession {
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  late _R17LoopbackPeerSession remote;

  @override
  String get transportType => 'direct-r17-loopback';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    remote._messages.add(<String, dynamic>{'type': type, ...payload});
  }

  @override
  Future<void> close() => _messages.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A04-W1-10 AUX-025.sync automatic Direct controller completes Client-to-Host-to-Client sync',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('r17-a04-w1-10-direct-');
      addTearDown(() => directory.delete(recursive: true));
      final hostFile = File('${directory.path}/host.sqlite');
      final hostSeed = await M03Fixture.open(
        file: hostFile,
        role: DeviceRole.host,
        syncMode: SyncMode.directConnected,
      );
      const hostCustomerId = 'r17-a04-w1-10-host-customer';
      final hostCustomerTime = DateTime.utc(2026, 12, 29, 11);
      await hostSeed.store.commerce.addOrUpdateCustomer(
        Customer(
          id: hostCustomerId,
          name: 'R17 Direct Host customer',
          phone: '+1-555-0110',
          address: 'Direct peer readback',
          createdAt: hostCustomerTime,
          updatedAt: hostCustomerTime,
        ),
      );
      final hostIdentity = hostSeed.store.runtime.identity;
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

      const outboundId = 'r17-a04-w1-10-client-customer-command';
      const clientCustomerId = 'r17-a04-w1-10-client-customer';
      final now = DateTime.utc(2026, 12, 29, 12);
      final clientChange = SyncChange(
        id: outboundId,
        entityType: 'customer',
        entityId: clientCustomerId,
        operation: 'create',
        deviceId: fixture.store.sync.deviceId,
        storeId: hostIdentity.storeId,
        branchId: hostIdentity.branchId,
        storeEpoch: hostIdentity.storeEpoch,
        createdAt: now,
        payload: <String, dynamic>{
          'id': clientCustomerId,
          'name': 'R17 Direct Client customer',
          'phone': '+1-555-0111',
          'address': 'Client command to Host',
          'createdAt': now.toIso8601String(),
          'updatedAt': now.toIso8601String(),
          'deviceId': fixture.store.sync.deviceId,
          'syncStatus': 'pending',
          'storeId': hostIdentity.storeId,
          'branchId': hostIdentity.branchId,
          'version': 1,
        },
      );
      await LocalDatabaseService.upsertSyncChange(clientChange);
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

      final hostRaw = _R17LoopbackPeerSession();
      final clientRaw = _R17LoopbackPeerSession();
      hostRaw.remote = clientRaw;
      clientRaw.remote = hostRaw;
      final sessionKey = List<int>.generate(32, (index) => index + 4);
      final expiresAt = DateTime.now().toUtc().add(const Duration(minutes: 5));
      final hostConnection = AuthenticatedPeerSession(
        inner: hostRaw,
        sessionId: 'r17-a04-w1-10-session',
        sessionKey: sessionKey,
        expiresAt: expiresAt,
      );
      final clientConnection = AuthenticatedPeerSession(
        inner: clientRaw,
        sessionId: 'r17-a04-w1-10-session',
        sessionKey: sessionKey,
        expiresAt: expiresAt,
      );
      final hostPeer = DirectPeerHostEndpoint(
        hostConnection,
        onRequest: (kind, payload) async {
          await LocalDatabaseService.useSqliteDatabaseForTesting(hostDatabase);
          try {
            return await hostEndpoint.handleRequest(kind, payload);
          } finally {
            await LocalDatabaseService.useSqliteDatabaseForTesting(
              fixture.database,
            );
          }
        },
      );
      final clientRequest = DirectPeerRequestSession(clientConnection);
      addTearDown(() async {
        await clientRequest.close();
        await hostPeer.close();
      });

      final adapter = DirectSyncTransportAdapter(
        fixture.store,
        settings: DirectSyncSettings(
          apiBaseUrl: 'http://127.0.0.1:1',
          peerDeviceId: hostIdentity.deviceId,
          setupComplete: true,
        ),
        clientSessionFactory: () async => clientRequest,
      );
      addTearDown(adapter.stopHostIfSupported);
      final controller = UnifiedAutoDirectSyncController(
        fixture.store,
        syncRunner: () => adapter.syncNow(),
      );

      await controller.tick();

      expect(
        fixture.store.commerce.customers.any((item) => item.id == hostCustomerId),
        isTrue,
      );
      final clientQueue = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(outboundId)],
      ).getSingle();
      final hostCommandRows = await hostDatabase.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(outboundId)],
      ).getSingle();
      final hostClientCustomer = await BusinessSqliteStore.queryCustomers(
        hostDatabase,
        query: 'R17 Direct Client customer',
      );
      final clientHostCustomer = await BusinessSqliteStore.queryCustomers(
        fixture.database,
        query: 'R17 Direct Host customer',
      );

      expect(clientQueue.read<String>('status'), 'synced');
      expect(hostCommandRows.read<int>('row_count'), 1);
      expect(hostClientCustomer.items.single.id, clientCustomerId);
      expect(clientHostCustomer.items.single.id, hostCustomerId);
    },
  );
}
