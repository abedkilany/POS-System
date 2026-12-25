import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

void main() {
  test('M03 admin subscriber list fetch decodes the selected endpoint response',
      () async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(request.method, 'GET');
      expect(request.url.path, '/api/admin/subscribers');
      expect(request.headers['accept'], 'application/json');
      expect(request.headers['authorization'], 'Bearer m03-admin-list-token');
      return http.Response(
        jsonEncode(<String, Object?>{
          'ok': true,
          'summary': <String, Object?>{'total': 1, 'active': 1},
          'subscribers': <Object?>[
            <String, Object?>{
              'account_id': 'm03-subscriber-list-account',
              'store_id': 'm03-subscriber-list-store',
              'subscription_id': 'm03-subscriber-list-subscription',
              'username': 'm03-list-user',
              'full_name': 'M03 List User',
              'store_slug': 'm03-list-store',
              'store_name': 'M03 List Store',
              'plan': 'standard',
              'subscription_status': 'active',
              'account_status': 'active',
              'devices_limit': 4,
              'device_count': 2,
              'direct_sync_enabled': true,
            },
          ],
        }),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    });
    final service = AccountAuthService(client: client);

    final result = await service.fetchAdminSubscribers(
      adminToken: ' m03-admin-list-token ',
    );

    expect(result.ok, isTrue);
    expect(result.summary, <String, dynamic>{'total': 1, 'active': 1});
    expect(result.subscribers, hasLength(1));
    expect(result.subscribers.single.accountId, 'm03-subscriber-list-account');
    expect(result.subscribers.single.storeName, 'M03 List Store');
    expect(result.subscribers.single.deviceCount, 2);
    expect(requests, 1);
    client.close();
  });

  test('M03 admin subscriber list rejects a blank token before HTTP',
      () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{"ok":true}', 200);
    });
    final service = AccountAuthService(client: client);

    final result = await service.fetchAdminSubscribers(adminToken: ' \t ');

    expect(result.ok, isFalse);
    expect(result.message, 'Please sign in again as admin@ventio.');
    expect(result.subscribers, isEmpty);
    expect(requests, 0);
    client.close();
  });

  test('M03 overlapping admin subscriber list reads retain both responses',
      () async {
    final bothRequestsReceived = Completer<void>();
    var requests = 0;
    final client = MockClient((request) async {
      final ordinal = ++requests;
      expect(request.method, 'GET');
      expect(request.url.path, '/api/admin/subscribers');
      expect(request.headers['authorization'], 'Bearer m03-admin-list-token');
      if (requests == 2) bothRequestsReceived.complete();
      await bothRequestsReceived.future;
      return http.Response(
        jsonEncode(<String, Object?>{
          'ok': true,
          'summary': <String, Object?>{'requestOrdinal': ordinal},
          'subscribers': <Object?>[],
        }),
        200,
      );
    });
    final service = AccountAuthService(client: client);

    final results = await Future.wait<AdminSubscribersResult>([
      service.fetchAdminSubscribers(adminToken: 'm03-admin-list-token'),
      service.fetchAdminSubscribers(adminToken: 'm03-admin-list-token'),
    ]);

    expect(requests, 2);
    expect(results, everyElement(predicate<AdminSubscribersResult>((result) => result.ok)));
    expect(
      results.map((result) => result.summary['requestOrdinal']).toSet(),
      <int>{1, 2},
    );
    client.close();
  });
}
