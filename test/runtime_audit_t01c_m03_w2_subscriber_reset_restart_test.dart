import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('AUX-023 reset issuance keeps only auth cache across file reopen',
      () async {
    final directory = Directory.systemTemp.createTempSync(
      'm03-reset-restart-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final databaseFile = File('${directory.path}/admin.sqlite');
    final secureValues = <String, String>{};
    var fixture = await M03Fixture.open(
      file: databaseFile,
      secureStorageValues: secureValues,
    );
    addTearDown(() => fixture.close());
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-reset-restart-admin',
      storeId: '',
      branchId: '',
      subscriptionStatus: 'active',
      adminToken: 'm03-reset-restart-token',
    ));
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/admin/password-reset');
      expect(request.headers['Authorization'],
          'Bearer m03-reset-restart-token');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body.keys.toSet(), <String>{'requestId', 'accountId', 'reason'});
      expect(body['requestId'], isA<String>());
      expect((body['requestId'] as String).trim(), isNotEmpty);
      expect(body['accountId'], 'm03-reset-restart-account');
      expect(body['reason'], 'restart boundary check');
      return http.Response(
        '{"ok":true,"resetCode":"M03-RESET-RESTART-CODE"}',
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    });
    const subscriber = AdminSubscriber(
      accountId: 'm03-reset-restart-account',
      storeId: 'ST-M03-RESET-RESTART',
      subscriptionId: 'm03-reset-restart-subscription',
      username: 'owner',
      fullName: 'M03 Reset Restart Owner',
      storeSlug: 'm03-reset-restart',
      storeName: 'M03 Reset Restart Store',
      plan: 'standard',
      subscriptionStatus: 'active',
      accountStatus: 'active',
      devicesLimit: 1,
      deviceCount: 1,
      directSyncEnabled: false,
    );

    final result = await AccountAuthService(client: client)
        .createAdminPasswordReset(
      adminToken: 'm03-reset-restart-token',
      subscriber: subscriber,
      reason: 'restart boundary check',
      requestId: 'm03-reset-restart-001',
    );
    expect(result.ok, isTrue);
    expect(result.resetCode, 'M03-RESET-RESTART-CODE');
    await fixture.close();
    fixture = await M03Fixture.open(
      file: databaseFile,
      secureStorageValues: secureValues,
    );

    final cacheAfterReopen = AccountAuthCache.load();
    expect(cacheAfterReopen?.accountId, 'm03-reset-restart-admin');
    expect(cacheAfterReopen?.adminToken, 'm03-reset-restart-token');
    final persistedResetCode = await fixture.database.customSelect(
      "SELECT COUNT(*) AS count FROM settings WHERE value LIKE '%M03-RESET-RESTART-CODE%'",
    ).getSingle();
    expect(persistedResetCode.read<int>('count'), 0);
  });
}
