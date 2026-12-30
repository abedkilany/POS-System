import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _secureChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
const _refreshTokenKey = 'account_auth_refresh_token_v1';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-NEXT-A04-AUX-078-LOCAL-01 failed token publication restores cache and intent',
    () async {
      final file = File(
        '${Directory.systemTemp.path}/t01c-entitlement-publish-${DateTime.now().microsecondsSinceEpoch}.sqlite',
      );
      final secure = <String, String>{};
      final fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secure,
      );
      addTearDown(() async {
        await fixture.close();
        if (file.existsSync()) await file.delete();
      });
      await AccountAuthCache.save(
        const AccountAuthCache(
          mode: 'login',
          accountId: 't01c-publish-account',
          storeId: 'ST-M03AUDIT',
          branchId: 'BR-M03AUDIT',
          subscriptionStatus: 'active',
          adminToken: 'old-admin-token',
          accountToken: 'old-account-token',
          refreshToken: 'old-refresh-token',
          directSyncEnabled: false,
        ),
      );
      final cacheBefore = LocalDatabaseService.getString(AccountAuthCache.key);
      final secureBefore = Map<String, String>.of(secure);
      final oldCache = AccountAuthCache.load()!;
      final requestId = await AccountAuthCache.ensurePendingRefreshRequestId(
        oldCache,
      );
      final pendingBefore =
          LocalDatabaseService.getString('account_auth_refresh_pending_v1');
      var failRefreshWrite = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureChannel, (call) async {
        final key =
            (call.arguments as Map?)?['key']?.toString() ?? '';
        switch (call.method) {
          case 'read':
            return secure[key];
          case 'write':
            if (key == _refreshTokenKey && failRefreshWrite) {
              failRefreshWrite = false;
              throw PlatformException(code: 'controlled-secure-write-failure');
            }
            secure[key] = call.arguments['value'] as String;
            return null;
          case 'delete':
            secure.remove(key);
            return null;
          case 'deleteAll':
            secure.clear();
            return null;
          case 'containsKey':
            return secure.containsKey(key);
          case 'readAll':
            return Map<String, String>.of(secure);
        }
        throw MissingPluginException(call.method);
      });

      await expectLater(
        AccountAuthService.cacheOnlineResult(
          const AccountAuthResult(
            ok: true,
            accountId: 't01c-publish-account',
            storeId: 'ST-M03AUDIT',
            branchId: 'BR-M03AUDIT',
            subscriptionStatus: 'active',
            adminToken: 'new-admin-token',
            accountToken: 'new-account-token',
            refreshToken: 'new-refresh-token',
          ),
          mode: 'login',
          completedRefreshRequestId: requestId,
        ),
        throwsA(isA<PlatformException>()),
      );

      expect(secure, secureBefore);
      expect(LocalDatabaseService.getString(AccountAuthCache.key), cacheBefore);
      expect(await AccountAuthCache.loadPendingRefreshRequestId(), requestId);
      expect(
        LocalDatabaseService.getString('account_auth_refresh_pending_v1'),
        pendingBefore,
      );
      expect(AccountAuthCache.load()?.adminToken, 'old-admin-token');
      expect(AccountAuthCache.load()?.accountToken, 'old-account-token');
      expect(AccountAuthCache.load()?.refreshToken, 'old-refresh-token');
    },
  );
}
