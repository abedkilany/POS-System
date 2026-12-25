import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_sync_engine.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-021 overlapping LAN pairing requests keep a persisted live code',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.host,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    final portProbe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = portProbe.port;
    await portProbe.close();
    final settings = LanSyncSettings(
      host: '127.0.0.1',
      port: port,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      secret: '',
    );
    await settings.save();
    final service = LanSyncService(fixture.store);
    addTearDown(service.stopHost);
    final engine = UnifiedSyncEngine(
      LanSyncTransportAdapter(service: service, settings: settings),
    );

    final results = await Future.wait([
      engine.createPairingCode(ttlMinutes: 5),
      engine.createPairingCode(ttlMinutes: 5),
    ]);
    expect(results, hasLength(2));
    for (final result in results) {
      if (result.ok) {
        expect(result.code, isNotEmpty);
        expect(result.expiresAt, isNotNull);
        expect(result.expiresAt!.isAfter(DateTime.now()), isTrue);
        expect(result.contract?.code, result.code);
      } else {
        expect(result.message, isNotEmpty);
        expect(result.error, isNotNull);
      }
    }
    final successfulCodes = results
        .where((result) => result.ok)
        .map((result) => result.code)
        .toList();

    expect(successfulCodes, isNotEmpty);
    expect(
      successfulCodes.length,
      results.where((result) => result.ok).length,
    );
    expect(successfulCodes.toSet(), hasLength(successfulCodes.length));
    final saved = LanSyncSettings.load();
    expect(successfulCodes, contains(saved.secret));
    expect(
      results.where((result) => result.ok).map((result) => result.expiresAt),
      contains(saved.pairingCodeExpiresAt),
    );
    expect(saved.setupComplete, isTrue);
    expect(saved.isHost, isTrue);
  });
}
