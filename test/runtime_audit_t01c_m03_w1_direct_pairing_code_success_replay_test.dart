import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('successful Direct pairing-code replay creates a second one-time code',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final requests = <http.Request>[];
    var responseCount = 0;
    final service = DirectControlPlaneService(
      fixture.store,
      client: MockClient((request) async {
        if (request.url.path != '/api/sync/pairing/create') {
          return http.Response('{"ok":false,"error":"not captured"}', 404);
        }
        requests.add(request);
        responseCount += 1;
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'code': 'M03-SERVER-CODE-$responseCount',
            'storeId': fixture.store.runtime.identity.storeId,
            'branchId': fixture.store.runtime.identity.branchId,
            'hostDeviceId': fixture.store.runtime.identity.deviceId,
            'expiresAt': '2099-01-02T03:04:05.000Z',
          }),
          200,
        );
      }),
    );
    const settings = VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'https://control.example.test',
    );

    final first = await service.createPairingCode(settings);
    final replay = await service.createPairingCode(settings);

    expect(first.ok, isTrue);
    expect(replay.ok, isTrue);
    expect(requests, hasLength(2));
    expect(requests[0].url.path, '/api/sync/pairing/create');
    expect(requests[1].url.path, requests[0].url.path);
    final firstBody = jsonDecode(requests[0].body) as Map<String, dynamic>;
    final replayBody = jsonDecode(requests[1].body) as Map<String, dynamic>;
    expect(firstBody['code'], isNot(replayBody['code']));
    expect(replay.code, isNot(first.code));
    expect(firstBody.containsKey('idempotencyKey'), isFalse);
    expect(replayBody.containsKey('idempotencyKey'), isFalse);
  });
}
