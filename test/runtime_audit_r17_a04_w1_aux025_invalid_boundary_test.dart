import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/sync_contracts.dart';
import 'package:ventio/core/sync_unified/unified_sync_engine.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R18 AUX-025.invalid_boundary automatic controller reports missing peer through the production Direct engine',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);
      final peerApi = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => peerApi.close(force: true));
      var requests = 0;
      peerApi.listen((request) async {
        requests++;
        await utf8.decoder.bind(request).join();
        request.response.statusCode = HttpStatus.ok;
        request.response.write('{}');
        await request.response.close();
      });

      final now = DateTime.utc(2026, 12, 29, 12);
      const changeId = 'r17-a04-w1-07-invalid-direct-peer';
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: changeId,
          entityType: 'product',
          entityId: 'r17-a04-w1-07-product',
          operation: 'update',
          deviceId: fixture.store.sync.deviceId,
          createdAt: now,
          payload: const <String, dynamic>{'id': 'r17-a04-w1-07-product'},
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
      await DirectSyncSettings(
        apiBaseUrl: 'http://127.0.0.1:${peerApi.port}',
        peerDeviceId: '  ',
        setupComplete: true,
        autoSyncEnabled: true,
      ).save();

      Future<Map<String, List<Map<String, Object?>>>> persistedRows() async => {
        for (final table in [
          'settings',
          'sync_events',
          'pending_sync_changes',
          'sync_queue',
        ])
          table:
              (await fixture.database
                      .customSelect('SELECT * FROM $table ORDER BY rowid')
                      .get())
                  .map((row) => row.data)
                  .toList(),
      };
      final before = await persistedRows();
      final identityBefore = fixture.store.runtime.identity.toJson();
      var handshakeAttempts = 0;
      final adapter = DirectSyncTransportAdapter(
        fixture.store,
        clientSessionFactory: () async {
          handshakeAttempts++;
          throw StateError('Unconfigured peer reached handshake');
        },
      );
      addTearDown(adapter.stopHostIfSupported);
      final engine = UnifiedSyncEngine(adapter);
      late UnifiedSyncResult result;
      final controller = UnifiedAutoDirectSyncController(
        fixture.store,
        syncRunner: () async => result = await engine.syncNow(),
      );
      addTearDown(controller.stop);
      SyncDiagnosticsLog.clearSyncTrace();
      await controller.tick();
      expect(result.ok, isFalse);
      expect(result.message, contains('Direct pairing is not configured'));
      expect(
        SyncDiagnosticsLog.syncTraceLines,
        contains(
          predicate<String>(
            (line) =>
                line.contains('autoDirect:tick result') &&
                line.contains('ok=false') &&
                line.contains('Direct pairing is not configured'),
          ),
        ),
      );
      expect(handshakeAttempts, 0);
      expect(await persistedRows(), before);
      expect(fixture.store.runtime.identity.toJson(), identityBefore);

      final durableQueue = await fixture.database
          .customSelect(
            'SELECT status FROM sync_queue WHERE change_id = ?',
            variables: <Variable<Object>>[Variable<String>(changeId)],
          )
          .getSingle();
      final durableEvent = await fixture.database
          .customSelect(
            'SELECT is_synced FROM sync_events WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(changeId)],
          )
          .getSingle();
      expect(requests, 0);
      expect(durableQueue.read<String>('status'), 'pending');
      expect(
        fixture.store.sync.queue
            .singleWhere((item) => item.changeId == changeId)
            .status,
        'pending',
      );
      expect(durableEvent.read<int>('is_synced'), 0);
    },
  );
}
