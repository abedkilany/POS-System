import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping Direct pairing-code requests receive distinct codes',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final requests = <http.Request>[];
    final bothRequestsEntered = Completer<void>();
    final releaseResponses = Completer<void>();
    final service = DirectControlPlaneService(
      fixture.store,
      client: MockClient((request) async {
        requests.add(request);
        if (requests.length == 2 && !bothRequestsEntered.isCompleted) {
          bothRequestsEntered.complete();
        }
        await releaseResponses.future;
        return http.Response('{"error":"temporary broker failure"}', 503);
      }),
    );
    const settings = VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'https://control.example.test',
    );

    final first = service.createPairingCode(settings);
    final second = service.createPairingCode(settings);
    await bothRequestsEntered.future;
    releaseResponses.complete();
    final results = await Future.wait(<Future<DirectPairingCodeResult>>[
      first,
      second,
    ]);

    expect(results.every((result) => !result.ok), isTrue);
    expect(requests, hasLength(2));
    final codes = requests
        .map((request) =>
            (jsonDecode(request.body) as Map<String, dynamic>)['code'] as String)
        .toSet();
    expect(codes, hasLength(2));
    expect(codes.every((code) => code.isNotEmpty), isTrue);
  });
}
