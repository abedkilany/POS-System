import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/sync_contracts.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

class _LocalConnectionBoundary extends LanSyncService {
  _LocalConnectionBoundary(super.store, this.failureMessages);

  final List<String> failureMessages;
  final List<({String host, int port, String token})> requests = [];

  @override
  Future<LanSyncResult> testConnection(String host,
      {int port = 8787, String token = ''}) async {
    requests.add((host: host, port: port, token: token));
    return LanSyncResult(
      ok: false,
      message: failureMessages.removeAt(0),
    );
  }
}

void main() {
  test('LAN connection check maps local auth and conflict failures', () async {
    final directory = await Directory.systemTemp.createTemp('audit-w19-check-');
    final db = VentioDriftDatabase(NativeDatabase(File(
        '${directory.path}${Platform.pathSeparator}connection.sqlite')));
    await db.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(db);
    final identity = AppIdentity.defaults(
      deviceId: 'DV-W19-CONNECTION',
      platform: AppPlatformType.web,
    ).copyWith(
      storeId: 'ST-W19-CONNECTION',
      branchId: 'BR-W19-CONNECTION',
      deviceId: 'DV-W19-CONNECTION-CLIENT',
      deviceRole: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
      activeSyncTransport: 'lan',
      deviceToken: 'fixture-lan-token',
    );
    await LocalDatabaseService.setString(
        'app_identity_v1', jsonEncode(identity.toJson()));
    await LocalDatabaseService.flushPendingWrites();
    final store = AppStore();
    await store.runtime.initialize();

    try {
      final boundary = _LocalConnectionBoundary(
        store,
        <String>['401 Unauthorized', '409 Conflict detected'],
      );
      final adapter = LanSyncTransportAdapter(
        service: boundary,
        settings: const LanSyncSettings(
          host: 'fixture-lan-host.invalid',
          port: 18788,
          autoSyncEnabled: true,
          hostModeEnabled: false,
          setupComplete: true,
          mode: LanSyncDeviceMode.client,
          secret: 'fixture-pair-token',
        ),
      );

      final unauthorized = await adapter.testConnection();
      final conflict = await adapter.testConnection();

      expect(unauthorized.ok, isFalse);
      expect(unauthorized.error.code, UnifiedSyncErrorCode.unauthorized);
      expect(unauthorized.message, '401 Unauthorized');
      expect(conflict.ok, isFalse);
      expect(conflict.error.code, UnifiedSyncErrorCode.conflict);
      expect(conflict.message, '409 Conflict detected');
      expect(boundary.requests, <({String host, int port, String token})>[
        (
          host: 'fixture-lan-host.invalid',
          port: 18788,
          token: 'fixture-pair-token',
        ),
        (
          host: 'fixture-lan-host.invalid',
          port: 18788,
          token: 'fixture-pair-token',
        ),
      ]);
    } finally {
      store.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
