import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

void main() {
  test('online logout service sends remote session revocation (R61)', () async {
    http.Request? captured;
    final service = AccountAuthService(
      client: MockClient((request) async {
        captured = request;
        return http.Response('', 204);
      }),
    );

    await service.logout(
      accountToken: 'account-session-token',
      refreshToken: 'refresh-session-token',
    );

    expect(captured, isNotNull);
    expect(captured!.method, 'POST');
    expect(captured!.url.path, '/api/auth/logout');
    expect(captured!.headers['Authorization'], 'Bearer account-session-token');
    expect(jsonDecode(captured!.body), <String, dynamic>{
      'refreshToken': 'refresh-session-token',
    });
  });

  test(
    'admin password reset service sends the reason and returns the reset code',
    () async {
      http.Request? captured;
      final service = AccountAuthService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ok': true,
              'message': 'reset created',
              'resetCode': 'AUDIT-RESET-CODE',
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }),
      );
      const subscriber = AdminSubscriber(
        accountId: 'audit-platform-reset-account',
        storeId: 'ST-AUDIT-RESET',
        subscriptionId: 'audit-platform-reset-subscription',
        username: 'owner',
        fullName: 'Store Owner',
        storeSlug: 'reset-store',
        storeName: 'Reset Store',
        plan: 'standard',
        subscriptionStatus: 'active',
        accountStatus: 'active',
        devicesLimit: 2,
        deviceCount: 1,
        directSyncEnabled: false,
      );

      final result = await service.createAdminPasswordReset(
        adminToken: 'platform-admin-token',
        requestId: 'audit-reset-intent-1',
        subscriber: subscriber,
        reason: '  owner requested recovery  ',
      );

      expect(result.ok, isTrue);
      expect(result.resetCode, 'AUDIT-RESET-CODE');
      expect(captured, isNotNull);
      expect(captured!.method, 'POST');
      expect(captured!.url.path, '/api/admin/password-reset');
      expect(captured!.headers['Authorization'], 'Bearer platform-admin-token');
      expect(jsonDecode(captured!.body), <String, dynamic>{
        'requestId': 'audit-reset-intent-1',
        'accountId': 'audit-platform-reset-account',
        'reason': 'owner requested recovery',
      });
    },
  );

  test(
    'subscriber admin service sends the normalized update and returns success',
    () async {
      http.Request? captured;
      final service = AccountAuthService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode(<String, dynamic>{'ok': true, 'message': 'updated'}),
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }),
      );
      const subscriber = AdminSubscriber(
        accountId: 'audit-platform-account',
        storeId: 'ST-AUDIT-PLATFORM',
        subscriptionId: 'audit-platform-subscription',
        username: 'old-name',
        fullName: 'Old Name',
        storeSlug: 'old-store',
        storeName: 'Old Store',
        plan: 'trial',
        subscriptionStatus: 'trialing',
        accountStatus: 'active',
        devicesLimit: 2,
        deviceCount: 1,
        directSyncEnabled: false,
      );
      final trialEndsAt = DateTime.utc(2026, 9, 1, 12);

      final result = await service.updateAdminSubscriber(
        adminToken: ' platform-admin-token ',
        requestId: 'audit-update-intent-1',
        subscriber: subscriber,
        username: '  New_Name ',
        fullName: ' New Subscriber ',
        storeName: ' Audit Store ',
        storeSlug: '  AUDIT-STORE ',
        accountStatus: ' ACTIVE ',
        plan: ' STANDARD ',
        subscriptionStatus: ' ACTIVE ',
        devicesLimit: 4,
        directSyncEnabled: true,
        trialEndsAt: trialEndsAt,
      );

      expect(result.ok, isTrue);
      expect(captured, isNotNull);
      expect(captured!.method, 'PATCH');
      expect(captured!.url.path, '/api/admin/subscribers');
      expect(captured!.headers['Authorization'], 'Bearer platform-admin-token');
      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(body, <String, dynamic>{
        'requestId': 'audit-update-intent-1',
        'accountId': 'audit-platform-account',
        'username': 'new_name',
        'fullName': 'New Subscriber',
        'storeName': 'Audit Store',
        'storeSlug': 'audit-store',
        'accountStatus': 'active',
        'plan': 'standard',
        'subscriptionStatus': 'active',
        'devicesLimit': 4,
        'directSyncEnabled': true,
        'trialEndsAt': '2026-09-01T12:00:00.000Z',
      });
    },
  );
}
