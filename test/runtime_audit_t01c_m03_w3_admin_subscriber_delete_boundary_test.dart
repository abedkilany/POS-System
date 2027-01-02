import 'dart:convert';
import 'dart:async';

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
        'requestId': 'm03-delete-selected-001',
        'accountId': _subscriber.accountId,
      });
      return http.Response('{"ok":true,"message":"deleted"}', 200);
    });
    final service = AccountAuthService(client: client);

    final result = await service.deleteAdminSubscriber(
      adminToken: ' m03-admin-token ',
      requestId: 'm03-delete-selected-001',
      subscriber: _subscriber,
    );

    expect(result.ok, isTrue);
    expect(result.message, 'deleted');
    expect(requests, 1);
    client.close();
  });

  test('M03 successful subscriber delete decodes its endpoint result',
      () async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(request.method, 'DELETE');
      expect(request.url.path, '/api/admin/subscribers');
      expect(jsonDecode(request.body), <String, Object?>{
        'requestId': 'm03-delete-decode-001',
        'accountId': _subscriber.accountId,
      });
      return http.Response(
        '{"ok":true,"message":"M03 account removed",'
        '"accountId":"${_subscriber.accountId}"}',
        200,
      );
    });
    final service = AccountAuthService(client: client);

    final result = await service.deleteAdminSubscriber(
      adminToken: 'm03-admin-token',
      requestId: 'm03-delete-decode-001',
      subscriber: _subscriber,
    );

    expect(requests, 1);
    expect(result.ok, isTrue);
    expect(result.message, 'M03 account removed');
    expect(result.accountId, _subscriber.accountId);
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
      requestId: 'm03-delete-no-admin-token',
      subscriber: _subscriber,
    );

    expect(result.ok, isFalse);
    expect(result.message, 'Please sign in again as admin@ventio.');
    expect(requests, 0);
    client.close();
  });

  test('M03 overlapping subscriber deletes preserve both request identities',
      () async {
    final bothRequestsReceived = Completer<void>();
    final accountIds = <String>[];
    final requestIds = <String>[];
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      accountIds.add(body['accountId'] as String);
      requestIds.add(body['requestId'] as String);
      if (accountIds.length == 2) bothRequestsReceived.complete();
      await bothRequestsReceived.future;
      return http.Response('{"ok":true,"message":"deleted"}', 200);
    });
    final service = AccountAuthService(client: client);
    final otherSubscriber = AdminSubscriber(
      accountId: 'm03-subscriber-account-23',
      storeId: _subscriber.storeId,
      subscriptionId: 'm03-subscriber-subscription-23',
      username: 'm03-subscriber-23',
      fullName: 'M03 subscriber 23',
      storeSlug: _subscriber.storeSlug,
      storeName: _subscriber.storeName,
      plan: _subscriber.plan,
      subscriptionStatus: _subscriber.subscriptionStatus,
      accountStatus: _subscriber.accountStatus,
      devicesLimit: _subscriber.devicesLimit,
      deviceCount: _subscriber.deviceCount,
      directSyncEnabled: _subscriber.directSyncEnabled,
    );

    final results = await Future.wait<AccountAuthResult>([
      service.deleteAdminSubscriber(
        adminToken: 'm03-admin-token',
        requestId: 'm03-delete-concurrent-a',
        subscriber: _subscriber,
      ),
      service.deleteAdminSubscriber(
        adminToken: 'm03-admin-token',
        requestId: 'm03-delete-concurrent-b',
        subscriber: otherSubscriber,
      ),
    ]);

    expect(accountIds.toSet(), <String>{
      _subscriber.accountId,
      otherSubscriber.accountId,
    });
    expect(requestIds.toSet(), <String>{
      'm03-delete-concurrent-a',
      'm03-delete-concurrent-b',
    });
    expect(results, everyElement(predicate<AccountAuthResult>((result) => result.ok)));
    client.close();
  });

  test('M03 replayed subscriber delete sends the same account twice', () async {
    final accountIds = <String>[];
    final requestIds = <String>[];
    final client = MockClient((request) async {
      expect(request.method, 'DELETE');
      expect(request.url.path, '/api/admin/subscribers');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      accountIds.add(body['accountId'] as String);
      requestIds.add(body['requestId'] as String);
      return http.Response('{"ok":true,"message":"deleted"}', 200);
    });
    final service = AccountAuthService(client: client);

    final first = await service.deleteAdminSubscriber(
      adminToken: 'm03-admin-token',
      requestId: 'm03-delete-replay-001',
      subscriber: _subscriber,
    );
    final replay = await service.deleteAdminSubscriber(
      adminToken: 'm03-admin-token',
      requestId: 'm03-delete-replay-001',
      subscriber: _subscriber,
    );

    expect(first.ok, isTrue);
    expect(replay.ok, isTrue);
    expect(accountIds, <String>[
      _subscriber.accountId,
      _subscriber.accountId,
    ]);
    expect(requestIds, <String>[
      'm03-delete-replay-001',
      'm03-delete-replay-001',
    ]);
    client.close();
  });
}
