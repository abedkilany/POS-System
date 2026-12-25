import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed Direct pairing-code retry generates a fresh one-time code',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final requests = <http.Request>[];
    final service = DirectControlPlaneService(
      fixture.store,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('{"error":"temporary broker failure"}', 503);
      }),
    );
    const settings = VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'https://control.example.test',
    );

    final first = await service.createPairingCode(settings);
    final second = await service.createPairingCode(settings);

    expect(first.ok, isFalse);
    expect(second.ok, isFalse);
    expect(requests, hasLength(2));
    final firstBody = jsonDecode(requests[0].body) as Map<String, dynamic>;
    final secondBody = jsonDecode(requests[1].body) as Map<String, dynamic>;
    expect(requests[0].url.path, '/api/sync/pairing/create');
    expect(requests[1].url.path, requests[0].url.path);
    expect(firstBody['code'], isA<String>());
    expect(secondBody['code'], isA<String>());
    expect(firstBody['code'], isNot(secondBody['code']));
  });
}
