import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';

import 'helpers/dart_library_source.dart';

class _AuditHostPeer extends LanSyncService {
  _AuditHostPeer(super.store);

  int pushes = 0;
  int pulls = 0;

  @override
  Future<LanSyncResult> pushPendingOnly(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    pushes += 1;
    return const LanSyncResult(ok: true, message: 'host accepted client batch');
  }

  @override
  Future<LanSyncResult> pullChangesOnly(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    pulls += 1;
    await store.sync.applyRemoteChanges(<SyncChange>[
      SyncChange(
        id: 'r17-a04-w3-aux024-host-customer',
        entityType: 'customer',
        entityId: 'r17-a04-w3-aux024-customer',
        operation: 'create',
        deviceId: 'DV-R17-HOST',
        storeId: 'ST-R17-A04',
        branchId: 'BR-R17-A04',
        storeEpoch: 4,
        sequence: 1,
        createdAt: DateTime.utc(2026, 12, 1),
        payload: <String, dynamic>{
          'id': 'r17-a04-w3-aux024-customer',
          'name': 'R17 LAN Host Customer',
          'phone': '555-0104',
          'address': 'Audit branch',
          'createdAt': '2026-12-01T00:00:00.000Z',
          'updatedAt': '2026-12-01T00:00:00.000Z',
          'storeId': 'ST-R17-A04',
          'branchId': 'BR-R17-A04',
          'version': 1,
        },
      ),
    ], markAppliedAsSynced: true);
    return const LanSyncResult(ok: true, message: 'host changes applied');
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
    'automatic LAN client route reaches the LAN engine and applies a Host customer',
    () async {
      final controllerSource = readDartLibrarySource(
        'lib/core/sync_unified/unified_auto_sync_controller.dart',
      );
      final clientSync = extractDartMethodSource(
        controllerSource,
        'Future<void> runClientSync()',
      );
      final start = extractDartMethodSource(
        controllerSource,
        'Future<void> start()',
      );
      expect(start, contains('unawaited(runClientSync())'));
      expect(clientSync, contains('await _syncRunner!(settings, onProgress)'));
      expect(
        clientSync,
        contains(
          'await store.sync.retryFailed(target: UnifiedSyncQueueTarget.host)',
        ),
      );

      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A04-CLIENT',
        platform: AppPlatformType.web,
      ).copyWith(
        storeId: 'ST-R17-A04',
        branchId: 'BR-R17-A04',
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
        activeSyncTransport: 'lan',
        deviceToken: 'r17-a04-client-token',
        storeEpoch: 4,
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

      const settings = LanSyncSettings(
        host: 'r17-host-fixture',
        port: 8787,
        autoSyncEnabled: true,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'r17-a04-host-secret',
      );
      await settings.save();

      final peer = _AuditHostPeer(client);
      final controller = UnifiedAutoLanSyncController(
        client,
        syncRunner: (settings, onProgress) => LanSyncTransportAdapter(
          service: peer,
          settings: settings,
        ).syncNow(onProgress: onProgress),
      );
      await controller.runClientSync();

      expect(peer.pushes, 1);
      expect(peer.pulls, 1);
      expect(
        client.commerce.customers
            .where((customer) => customer.id == 'r17-a04-w3-aux024-customer')
            .single
            .name,
        'R17 LAN Host Customer',
      );
    },
  );
}
