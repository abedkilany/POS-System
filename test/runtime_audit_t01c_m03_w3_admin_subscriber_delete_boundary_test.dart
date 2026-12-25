import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

const _subscriber = AdminSubscriber(
  accountId: 'm03-subscriber-account-22',
  storeId: 'm03-subscriber-store-22',
  subscriptionId: 'm03-subscriber-subscription-22',
  username: 'm03-subscriber-22',
  fullName: 'M03 subscriber 22',
  storeSlug: 'm03-subscriber-store',
  storeName: 'M03 subscriber store',
  plan: 'standard',
  subscriptionStatus: 'active',
  accountStatus: 'active',
  devicesLimit: 3,
  deviceCount: 1,
  directSyncEnabled: false,
);

void main() {
  test('M03 subscriber delete sends the selected account to the admin endpoint',
      () async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(request.method, 'DELETE');
      expect(request.url.path, '/api/admin/subscribers');
      expect(request.headers['authorization'], 'Bearer m03-admin-token');
      expect(request.headers['content-type'], 'application/json');
      expect(jsonDecode(request.body), <String, Object?>{
        'accountId': _subscriber.accountId,
      });
      return http.Response('{"ok":true,"message":"deleted"}', 200);
    });
    final service = AccountAuthService(client: client);

    final result = await service.deleteAdminSubscriber(
      adminToken: ' m03-admin-token ',
      subscriber: _subscriber,
    );

    expect(result.ok, isTrue);
    expect(result.message, 'deleted');
    expect(requests, 1);
    client.close();
  });

  test('M03 subscriber delete rejects a blank admin token before HTTP',
      () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{"ok":true}', 200);
    });
    final service = AccountAuthService(client: client);

    final result = await service.deleteAdminSubscriber(
      adminToken: ' \t ',
      subscriber: _subscriber,
    );

    expect(result.ok, isFalse);
    expect(result.message, 'Please sign in again as admin@ventio.');
    expect(requests, 0);
    client.close();
  });
}
