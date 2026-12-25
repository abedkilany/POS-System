import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('successful Direct pairing claim persists the client setup', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    addTearDown(fixture.close);
    final before = fixture.store.runtime.identity;
    final requests = <http.Request>[];
    final service = DirectControlPlaneService(
      fixture.store,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': before.storeId,
            'branchId': before.branchId,
            'hostDeviceId': 'm03-w1-direct-pair-host',
            'deviceId': before.deviceId,
            'deviceToken': 'm03-w1-direct-pair-client-token',
            'transport': 'direct',
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }),
    );
    const settings = VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'https://m03-direct-pair.example',
    );

    final result = await service.claimPairingCode(
      settings,
      'M03-W1-DIRECT-PAIR-OK',
    );

    expect(result.ok, isTrue);
    expect(requests, hasLength(1));
    expect(requests.single.url.path, '/api/sync/pairing/claim');
    expect(
      (jsonDecode(requests.single.body) as Map<String, dynamic>)['code'],
      'M03-W1-DIRECT-PAIR-OK',
    );
    final identity = fixture.store.runtime.identity;
    expect(identity.deviceRole, DeviceRole.client);
    expect(identity.deviceToken, 'm03-w1-direct-pair-client-token');
    expect(identity.syncMode, SyncMode.directConnected);
    expect(identity.activeSyncTransportNormalized, 'direct');
    final persistedIdentity = jsonDecode(
      LocalDatabaseService.getString('app_identity_v1')!,
    ) as Map<String, dynamic>;
    expect(persistedIdentity['deviceToken'], 'm03-w1-direct-pair-client-token');
    final directSettings = DirectSyncSettings.load();
    expect(directSettings.apiBaseUrl, settings.apiBaseUrl);
    expect(directSettings.peerDeviceId, 'm03-w1-direct-pair-host');
    expect(directSettings.setupComplete, isTrue);
  });
}
