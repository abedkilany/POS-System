import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

import 'helpers/dart_library_source.dart';

void main() {
  test(
    'AUD-T01C-NEXT-A03-SEC-012 same request identity crosses repeated password dispatch',
    () async {
      final requests = <http.Request>[];
      final service = AccountAuthService(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(<String, dynamic>{'ok': true, 'message': 'changed'}),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }),
      );
      const requestId = 'audit-sec012-stable-intent';

      final first = await service.changePassword(
        accountToken: 'authorized-token',
        currentPassword: 'BeforePassword456',
        newPassword: 'AfterPassword456',
        requestId: requestId,
      );
      final replay = await service.changePassword(
        accountToken: 'authorized-token',
        currentPassword: 'BeforePassword456',
        newPassword: 'AfterPassword456',
        requestId: requestId,
      );

      expect(first.ok, isTrue);
      expect(replay.ok, isTrue);
      expect(requests, hasLength(2));
      expect(requests.map((request) => request.headers['idempotency-key']),
          everyElement(requestId));
      expect(requests.map((request) => request.url.path),
          everyElement(endsWith('/api/account/change-password')));
      expect(requests.map((request) => jsonDecode(request.body)),
          everyElement(<String, dynamic>{
            'currentPassword': 'BeforePassword456',
            'newPassword': 'AfterPassword456',
          }));
    },
  );

  test('AUD-T01C-NEXT-A03-SEC-012 separate intents receive different IDs', () {
    expect(AccountAuthService.newRequestId(), isNot(AccountAuthService.newRequestId()));
  });

  test('AUD-T01C-NEXT-A03-SEC-012 server serializes and receipts password writes',
      () {
    final source = readDartFileSource('server_api/account/change-password.js');
    final begin = source.indexOf("await client.query('begin')");
    final lock = source.indexOf('for update of a');
    final replay = source.indexOf('select request_fingerprint, response_json');
    final mismatch = source.indexOf('Request ID was already used for a different password change.');
    final passwordWrite = source.indexOf('update app_accounts set password_hash');
    final revokeOthers = source.indexOf('update auth_sessions');
    final receiptWrite = source.indexOf('insert into auth_operation_receipts');
    final commit = source.indexOf("await client.query('commit')", receiptWrite);

    expect(begin, greaterThanOrEqualTo(0));
    expect(lock, greaterThan(begin));
    expect(replay, greaterThan(lock));
    expect(mismatch, greaterThan(replay));
    expect(passwordWrite, greaterThan(replay));
    expect(revokeOthers, greaterThan(passwordWrite));
    expect(receiptWrite, greaterThan(revokeOthers));
    expect(commit, greaterThan(receiptWrite));
    expect(source, contains("id <> $2 and revoked_at is null"));
    expect(source, contains('request_fingerprint !== fingerprint'));
    expect(source, contains('return res.status(200).json(receipts.rows[0].response_json)'));
    expect(source, contains('rollback'));
  });
}
