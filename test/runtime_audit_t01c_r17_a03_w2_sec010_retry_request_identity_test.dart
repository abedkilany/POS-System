import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

void main() {
  test(
    'R17-A03-W2 SEC-010 repeated support reset intent emits two requests without identity',
    () async {
      final requests = <http.Request>[];
      final service = AccountAuthService(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(<String, dynamic>{'ok': true, 'message': 'reset'}),
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }),
      );

      final first = await service.confirmSupportPasswordReset(
        loginName: 'owner@phase5-store',
        resetCode: 'AUDIT-RESET-CODE',
        newPassword: 'RepeatedResetPass456',
      );
      final repeated = await service.confirmSupportPasswordReset(
        loginName: 'owner@phase5-store',
        resetCode: 'AUDIT-RESET-CODE',
        newPassword: 'RepeatedResetPass456',
      );

      expect(first.ok, isTrue);
      expect(repeated.ok, isTrue);
      expect(requests, hasLength(2));
      expect(requests[0].method, 'POST');
      expect(requests[1].method, 'POST');
      expect(requests[0].url.path, endsWith('/api/auth/password-reset'));
      expect(requests[1].url.path, endsWith('/api/auth/password-reset'));
      expect(jsonDecode(requests[0].body), jsonDecode(requests[1].body));
      expect(jsonDecode(requests[0].body), <String, dynamic>{
        'loginName': 'owner@phase5-store',
        'resetCode': 'AUDIT-RESET-CODE',
        'newPassword': 'RepeatedResetPass456',
      });
      expect(requests[0].headers.containsKey('idempotency-key'), isFalse);
      expect(requests[1].headers.containsKey('idempotency-key'), isFalse);
    },
  );
}
