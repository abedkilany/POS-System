import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-M02-W3-SEC-012-C-01 overlapping owner password calls reach transport together',
    () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w3-owner-password-concurrency.invalid',
      ).save();
      final bothStarted = Completer<void>();
      final releaseResponses = Completer<void>();
      final bodies = <Map<String, dynamic>>[];
      var callCount = 0;
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/account/change-password');
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        callCount += 1;
        if (callCount == 2 && !bothStarted.isCompleted) {
          bothStarted.complete();
        }
        await releaseResponses.future;
        return http.Response(
          jsonEncode(<String, dynamic>{'ok': true, 'message': 'updated'}),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);
      final service = AccountAuthService(client: client);

      final first = service.changePassword(
        accountToken: 'w3-concurrent-owner-token',
        currentPassword: 'CurrentOwnerPass123',
        newPassword: 'NextOwnerPass456',
      );
      final second = service.changePassword(
        accountToken: 'w3-concurrent-owner-token',
        currentPassword: 'CurrentOwnerPass123',
        newPassword: 'NextOwnerPass456',
      );
      var bothCallsReachedTransport = false;
      try {
        await bothStarted.future.timeout(const Duration(seconds: 2));
        bothCallsReachedTransport = true;
      } finally {
        if (!releaseResponses.isCompleted) releaseResponses.complete();
      }
      final results = await Future.wait(<Future<AccountAuthResult>>[first, second]);
      expect(bothCallsReachedTransport, isTrue);
      expect(callCount, 2);
      expect(bodies, <Map<String, dynamic>>[
        <String, dynamic>{
          'currentPassword': 'CurrentOwnerPass123',
          'newPassword': 'NextOwnerPass456',
        },
        <String, dynamic>{
          'currentPassword': 'CurrentOwnerPass123',
          'newPassword': 'NextOwnerPass456',
        },
      ]);
      expect(results, everyElement(isA<AccountAuthResult>()));
      expect(results.map((result) => result.ok), everyElement(isTrue));
    },
  );
}
