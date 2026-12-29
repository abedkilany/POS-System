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

  test('Direct pairing replay reuses the same Client identity and has no second effect',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    addTearDown(fixture.close);
    final before = fixture.store.runtime.identity;
    const code = 'R17-W2-DIRECT-REPLAY';
    final claims = <Map<String, dynamic>>[];
    var successfulClaims = 0;
    final pairingService = DirectPeerPairingService(
      fixture.store,
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        claims.add(body);
        if (claims.length == 1) {
          successfulClaims++;
          return http.Response(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': before.storeId,
            'branchId': before.branchId,
            'hostDeviceId': 'r17-w2-direct-replay-host',
            'deviceToken': 'r17-w2-direct-replay-token',
            'transport': 'direct',
          }), 200);
        }
        return http.Response(
          '{"ok":false,"error":"Pairing code expired or already used."}',
          409,
        );
      }),
    );
    addTearDown(pairingService.dispose);
    final adapter = DirectSyncTransportAdapter(
      fixture.store,
      settings: const DirectSyncSettings(
        apiBaseUrl: 'https://sync.example.test',
        peerDeviceId: '',
        setupComplete: false,
      ),
      pairingService: pairingService,
    );

    final first = await adapter.claimPairingCode(code);
    expect(first.ok, isTrue);
    final identityAfterFirst = fixture.store.runtime.identity.toJson();
    final persistedAfterFirst =
        LocalDatabaseService.getString('app_identity_v1');
    final settingsAfterFirst = DirectSyncSettings.load().toJson();

    final replay = await adapter.claimPairingCode(code);

    expect(replay.ok, isFalse);
    expect(claims, hasLength(2));
    expect(successfulClaims, 1);
    expect(claims.map((body) => body['code']).toList(), [code, code]);
    expect(claims.map((body) => body['deviceId']).toSet(), {before.deviceId});
    expect(claims.map((body) => body['devicePublicKey']).toSet(), hasLength(1));
    expect(claims.first['devicePublicKey'], isNotEmpty);
    expect(fixture.store.runtime.identity.toJson(), identityAfterFirst);
    expect(LocalDatabaseService.getString('app_identity_v1'), persistedAfterFirst);
    expect(DirectSyncSettings.load().toJson(), settingsAfterFirst);
  });
}
