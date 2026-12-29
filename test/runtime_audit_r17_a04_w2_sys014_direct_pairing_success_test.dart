import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_peer_pairing_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Direct adapter claims pairing and persists provisional Client identity',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    addTearDown(fixture.close);
    final current = fixture.store.runtime.identity;
    final requests = <Map<String, Object?>>[];
    final pairingService = DirectPeerPairingService(
      fixture.store,
      client: MockClient((request) async {
        requests.add(<String, Object?>{
          'url': request.url.toString(),
          'headers': request.headers,
          'body': jsonDecode(request.body),
        });
        return http.Response(jsonEncode(<String, Object?>{
          'ok': true,
          'storeId': current.storeId,
          'branchId': current.branchId,
          'hostDeviceId': 'r17-w2-direct-host',
          'deviceToken': 'r17-w2-direct-token',
          'transport': 'direct',
        }), 200, headers: {'content-type': 'application/json'});
      }),
    );
    addTearDown(pairingService.dispose);
    final settings = DirectSyncSettings(
      apiBaseUrl: 'https://sync.example.test',
      peerDeviceId: '',
      setupComplete: false,
    );
    final adapter = DirectSyncTransportAdapter(
      fixture.store,
      settings: settings,
      pairingService: pairingService,
    );

    final result = await adapter.claimPairingCode('R17-W2-DIRECT-CODE');

    expect(result.ok, isTrue);
    expect(result.contract?.snapshotAvailable, isFalse);
    expect(requests, hasLength(1));
    expect(requests.single['url'],
        'https://sync.example.test/api/sync/pairing/claim');
    final body = requests.single['body'] as Map<String, dynamic>;
    expect(body['code'], 'R17-W2-DIRECT-CODE');
    expect(body['deviceId'], current.deviceId);
    expect(body['deviceName'], current.deviceName);
    expect(body['platform'], current.platform.name);
    expect(body['devicePublicKey'], isNotEmpty);
    expect(result.identity?.deviceToken, 'r17-w2-direct-token');
    expect(result.identity?.hostDeviceId, 'r17-w2-direct-host');
    expect(result.identity?.syncMode, SyncMode.directConnected);
    expect(result.identity?.activeSyncTransportNormalized, 'direct');
    final persistedIdentity = jsonDecode(
      LocalDatabaseService.getString('app_identity_v1')!,
    ) as Map<String, dynamic>;
    expect(persistedIdentity['deviceToken'], 'r17-w2-direct-token');
    expect(persistedIdentity['hostDeviceId'], 'r17-w2-direct-host');
    expect(DirectSyncSettings.load().peerDeviceId, 'r17-w2-direct-host');
    expect(DirectSyncSettings.load().setupComplete, isFalse);
  });
}
