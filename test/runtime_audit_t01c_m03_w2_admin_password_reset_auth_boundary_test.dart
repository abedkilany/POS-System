import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

void main() {
  test(
    'AUX-023 concurrent password reset requests remain separate operations',
    () async {
      final requests = <http.Request>[];
      var responseNumber = 0;
      final service = AccountAuthService(
        client: MockClient((request) async {
          requests.add(request);
          responseNumber += 1;
          return http.Response(
            '{"ok":true,"resetCode":"M03-CONCURRENT-$responseNumber"}',
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }),
      );
      const subscriber = AdminSubscriber(
        accountId: 'm03-w2-concurrent-reset-account',
        storeId: 'ST-M03-CONCURRENT-RESET',
        subscriptionId: 'm03-w2-concurrent-reset-subscription',
        username: 'owner',
        fullName: 'Store Owner',
        storeSlug: 'm03-concurrent-reset',
        storeName: 'M03 Concurrent Reset',
        plan: 'standard',
        subscriptionStatus: 'active',
        accountStatus: 'active',
        devicesLimit: 2,
        deviceCount: 1,
        directSyncEnabled: false,
      );

      final results = await Future.wait<AccountAuthResult>(<Future<AccountAuthResult>>[
        service.createAdminPasswordReset(
          adminToken: 'platform-admin-token',
          subscriber: subscriber,
          reason: 'owner requested recovery',
          requestId: 'm03-reset-concurrent-a',
        ),
        service.createAdminPasswordReset(
          adminToken: 'platform-admin-token',
          subscriber: subscriber,
          reason: 'owner requested recovery',
          requestId: 'm03-reset-concurrent-b',
        ),
      ]);

      expect(results.every((result) => result.ok), isTrue);
      expect(requests, hasLength(2));
      expect(requests.map((request) => request.method), everyElement('POST'));
      expect(
        requests.map((request) =>
            (jsonDecode(request.body) as Map<String, dynamic>)['requestId'])
            .toSet(),
        <String>{'m03-reset-concurrent-a', 'm03-reset-concurrent-b'},
      );
      expect(results.map((result) => result.resetCode).toSet(),
          <String>{'M03-CONCURRENT-1', 'M03-CONCURRENT-2'});
    },
  );

  test(
    'AUX-023 empty subscriber account ID returns server validation error',
    () async {
      http.Request? captured;
      final service = AccountAuthService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            '{"ok":false,"error":"accountId is required"}',
            400,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }),
      );
      const subscriber = AdminSubscriber(
        accountId: '',
        storeId: 'ST-M03-EMPTY-ACCOUNT',
        subscriptionId: 'm03-w2-empty-account-subscription',
        username: 'owner',
        fullName: 'Store Owner',
        storeSlug: 'm03-empty-account',
        storeName: 'M03 Empty Account',
        plan: 'standard',
        subscriptionStatus: 'active',
        accountStatus: 'active',
        devicesLimit: 2,
        deviceCount: 1,
        directSyncEnabled: false,
      );

      final result = await service.createAdminPasswordReset(
        adminToken: 'platform-admin-token',
        subscriber: subscriber,
        reason: 'owner requested recovery',
        requestId: 'm03-reset-empty-account',
      );

      expect(result.ok, isFalse);
      expect(result.message, 'accountId is required');
      expect(captured, isNotNull);
      expect(jsonDecode(captured!.body), <String, String>{
        'requestId': 'm03-reset-empty-account',
        'accountId': '',
        'reason': 'owner requested recovery',
      });
    },
  );

  test(
    'AUX-023 subscriber password reset returns the requested reset code',
    () async {
      http.Request? captured;
      final service = AccountAuthService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            '{"ok":true,"resetCode":"M03-RESET-SUCCESS",'
            '"expiresAt":"2026-08-06T12:00:00Z"}',
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }),
      );
      const subscriber = AdminSubscriber(
        accountId: 'm03-w2-reset-success-account',
        storeId: 'ST-M03-RESET-SUCCESS',
        subscriptionId: 'm03-w2-reset-success-subscription',
        username: 'owner',
        fullName: 'Store Owner',
        storeSlug: 'm03-reset-success',
        storeName: 'M03 Reset Success',
        plan: 'standard',
        subscriptionStatus: 'active',
        accountStatus: 'active',
        devicesLimit: 2,
        deviceCount: 1,
        directSyncEnabled: false,
      );

      final result = await service.createAdminPasswordReset(
        adminToken: ' platform-admin-token ',
        subscriber: subscriber,
        reason: '  owner requested recovery  ',
        requestId: 'm03-reset-success-001',
      );

      expect(result.ok, isTrue);
      expect(result.resetCode, 'M03-RESET-SUCCESS');
      expect(captured, isNotNull);
      expect(captured!.method, 'POST');
      expect(captured!.url.path, '/api/admin/password-reset');
      expect(captured!.headers['Authorization'],
          'Bearer platform-admin-token');
      expect(jsonDecode(captured!.body), <String, String>{
        'requestId': 'm03-reset-success-001',
        'accountId': 'm03-w2-reset-success-account',
        'reason': 'owner requested recovery',
      });
    },
  );

  test(
    'M03 subscriber password reset rejects a missing admin token before HTTP',
    () async {
      var requestCount = 0;
      final service = AccountAuthService(
        client: MockClient((_) async {
          requestCount += 1;
          throw StateError('A request must not be sent without admin access.');
        }),
      );
      const subscriber = AdminSubscriber(
        accountId: 'm03-w2-no-admin-token-account',
        storeId: 'ST-M03-NO-ADMIN-TOKEN',
        subscriptionId: 'm03-w2-no-admin-token-subscription',
        username: 'owner',
        fullName: 'Store Owner',
        storeSlug: 'm03-no-admin-token',
        storeName: 'M03 No Admin Token',
        plan: 'standard',
        subscriptionStatus: 'active',
        accountStatus: 'active',
        devicesLimit: 2,
        deviceCount: 1,
        directSyncEnabled: false,
      );

      final result = await service.createAdminPasswordReset(
        adminToken: '  ',
        subscriber: subscriber,
        reason: 'owner requested recovery',
        requestId: 'm03-reset-no-admin-token',
      );

      expect(result.ok, isFalse);
      expect(result.message, 'Please sign in again as admin@ventio.');
      expect(requestCount, 0);
    },
  );

  test(
    'M03 replayed subscriber password reset reuses the same request identity',
    () async {
      final requests = <http.Request>[];
      final service = AccountAuthService(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            '{"ok":true,"resetCode":"M03-RESET-REPLAY"}',
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }),
      );
      const subscriber = AdminSubscriber(
        accountId: 'm03-w2-replayed-reset-account',
        storeId: 'ST-M03-REPLAYED-RESET',
        subscriptionId: 'm03-w2-replayed-reset-subscription',
        username: 'owner',
        fullName: 'Store Owner',
        storeSlug: 'm03-replayed-reset',
        storeName: 'M03 Replayed Reset',
        plan: 'standard',
        subscriptionStatus: 'active',
        accountStatus: 'active',
        devicesLimit: 2,
        deviceCount: 1,
        directSyncEnabled: false,
      );

      final first = await service.createAdminPasswordReset(
        adminToken: 'platform-admin-token',
        subscriber: subscriber,
        reason: 'owner requested recovery',
        requestId: 'm03-reset-replay-001',
      );
      final second = await service.createAdminPasswordReset(
        adminToken: 'platform-admin-token',
        subscriber: subscriber,
        reason: 'owner requested recovery',
        requestId: 'm03-reset-replay-001',
      );

      expect(first.resetCode, 'M03-RESET-REPLAY');
      expect(second.resetCode, first.resetCode);
      expect(requests, hasLength(2));
      expect(requests.map((request) => request.method), everyElement('POST'));
      expect(requests.map((request) => request.url.path),
          everyElement('/api/admin/password-reset'));
      expect(requests.map((request) => jsonDecode(request.body)),
          everyElement(<String, dynamic>{
            'requestId': 'm03-reset-replay-001',
            'accountId': 'm03-w2-replayed-reset-account',
            'reason': 'owner requested recovery',
          }));
    },
  );
}
