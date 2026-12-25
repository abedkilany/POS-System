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
    'AUD-T01C-M02-W1-SEC-012-RI-01 identical owner password change submits two unkeyed requests',
    () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w1-owner-password-replay.invalid',
      ).save();
      final requestBodies = <Map<String, dynamic>>[];
      final requestHeaders = <Map<String, String>>[];
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/account/change-password');
        requestBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        requestHeaders.add(request.headers);
        return http.Response(
          jsonEncode(<String, dynamic>{'ok': true, 'message': 'updated'}),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);

      final service = AccountAuthService(client: client);
      final first = await service.changePassword(
        accountToken: 'w1-replay-account-token',
        currentPassword: 'CurrentOwnerPass123',
        newPassword: 'NextOwnerPass456',
      );
      final second = await service.changePassword(
        accountToken: 'w1-replay-account-token',
        currentPassword: 'CurrentOwnerPass123',
        newPassword: 'NextOwnerPass456',
      );

      expect(first.ok, isTrue);
      expect(second.ok, isTrue);
      expect(requestBodies, <Map<String, dynamic>>[
        <String, dynamic>{
          'currentPassword': 'CurrentOwnerPass123',
          'newPassword': 'NextOwnerPass456',
        },
        <String, dynamic>{
          'currentPassword': 'CurrentOwnerPass123',
          'newPassword': 'NextOwnerPass456',
        },
      ]);
      for (final headers in requestHeaders) {
        expect(headers.keys, isNot(contains('idempotency-key')));
        expect(headers.keys, isNot(contains('x-idempotency-key')));
        expect(headers.keys, isNot(contains('x-request-id')));
      }
    },
  );
}
