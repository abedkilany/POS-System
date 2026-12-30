import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-NEXT-SEC-013 retry reuses one registration receipt and rejects altered intent',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const username = 'sec013owner';
      const password = M03Fixture.ownerPassword;
      const storeName = 'sec013-retry-shop';
      final requestId = await AccountAuthCache.pendingRegistrationRequestId(
        username: username,
        storeName: storeName,
      );
      final requestIds = <String>[];
      var remoteProvisionCount = 0;
      var loseFirstResponse = true;
      var currentPasswordStillMatches = true;
      var receiptSessionActive = true;
      final receipt = <String, Object?>{
        'ok': true,
        'message': 'Trial account created.',
        'accountId': 'acct-sec013',
        'storeId': 'ST-SEC013',
        'branchId': 'BR-SEC013',
        'username': username,
        'storeSlug': 'sec013-retry-shop',
        'storeName': storeName,
        'loginName': '$username@sec013-retry-shop',
        'subscriptionStatus': 'trial',
        'accountToken': 'sec013-account-token',
        'refreshToken': 'sec013-refresh-token',
      };
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/register');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requestIds.add(body['requestId'] as String);
        expect(body['username'], username);
        if (body['password'] != password || body['storeName'] != storeName) {
          return http.Response(
            jsonEncode({'ok': false, 'error': 'Registration requestId was already used with a different payload.'}),
            409,
          );
        }
        if (!currentPasswordStillMatches) {
          return http.Response(
            jsonEncode({'ok': false, 'error': 'Registered account is no longer available.'}),
            401,
          );
        }
        if (!receiptSessionActive) {
          return http.Response(
            jsonEncode({'ok': false, 'error': 'Registration session has expired or was revoked. Sign in normally.'}),
            401,
          );
        }
        if (remoteProvisionCount == 0) remoteProvisionCount = 1;
        if (loseFirstResponse) {
          loseFirstResponse = false;
          throw http.ClientException('response lost after registration receipt commit');
        }
        return http.Response(jsonEncode(receipt), 200);
      });
      final service = AccountAuthService(client: client);
      await expectLater(
        service.register(
          username: username,
          password: password,
          fullName: 'Administrator',
          storeName: storeName,
          requestId: requestId,
        ),
        throwsA(isA<http.ClientException>()),
      );
      final replay = await service.register(
        username: username,
        password: password,
        fullName: 'Administrator',
        storeName: storeName,
        requestId: await AccountAuthCache.pendingRegistrationRequestId(
          username: username,
          storeName: storeName,
        ),
      );
      expect(replay.ok, isTrue);
      expect(remoteProvisionCount, 1);
      expect(requestIds, hasLength(2));
      expect(requestIds.toSet(), {requestId});
      final conflicting = await service.register(
        username: username,
        password: 'different-password',
        fullName: 'Administrator',
        storeName: storeName,
        requestId: requestId,
      );
      expect(conflicting.ok, isFalse);
      expect(remoteProvisionCount, 1);
      currentPasswordStillMatches = false;
      final changedPasswordReplay = await service.register(
        username: username,
        password: password,
        fullName: 'Administrator',
        storeName: storeName,
        requestId: requestId,
      );
      expect(changedPasswordReplay.ok, isFalse);
      expect(changedPasswordReplay.accountToken, isEmpty);
      expect(changedPasswordReplay.refreshToken, isEmpty);
      currentPasswordStillMatches = true;
      receiptSessionActive = false;
      final revokedSessionReplay = await service.register(
        username: username,
        password: password,
        fullName: 'Administrator',
        storeName: storeName,
        requestId: requestId,
      );
      expect(revokedSessionReplay.ok, isFalse);
      expect(revokedSessionReplay.accountToken, isEmpty);
      expect(revokedSessionReplay.refreshToken, isEmpty);
      expect(remoteProvisionCount, 1);
      expect(
        await AccountAuthCache.pendingRegistrationRequestId(
          username: username,
          storeName: storeName,
        ),
        requestId,
      );
      final pendingIntent = LocalDatabaseService.getString(
        'account_auth_registration_intent_v1_'
        '${sha256.convert(utf8.encode(jsonEncode(<String>[username, storeName])))}',
      );
      expect(pendingIntent, isNot(contains(password)));
      expect(pendingIntent, isNot(contains('token')));
      expect(await BusinessSqliteStore.readUsers(fixture.database), isEmpty);
      expect(LocalDatabaseService.getString(AccountAuthCache.key), isNull);
    },
  );

  test(
    'AUD-T01C-NEXT-SEC-013 local projection failure keeps registration intent for replay',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const username = 'sec013owner';
      const password = M03Fixture.ownerPassword;
      const storeName = 'sec013-recovery-shop';
      const storeId = 'ST-SEC013';
      const branchId = 'BR-SEC013';
      final requestId = await AccountAuthCache.pendingRegistrationRequestId(
        username: username,
        storeName: storeName,
      );
      var remoteProvisionCount = 0;
      final serverReceipts = <String, Map<String, Object?>>{};
      final client = MockClient((request) async {
        expect(request.url.path, '/api/auth/register');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final replayRequestId = body['requestId'] as String;
        expect(replayRequestId, requestId);
        final result = serverReceipts.putIfAbsent(replayRequestId, () {
          remoteProvisionCount++;
          return <String, Object?>{
            'ok': true,
            'accountId': 'acct-sec013',
            'storeId': storeId,
            'branchId': branchId,
            'username': username,
            'storeName': storeName,
            'accountToken': 'sec013-account-token',
            'refreshToken': 'sec013-refresh-token',
          };
        });
        return http.Response(
          jsonEncode(result),
          200,
        );
      });
      final service = AccountAuthService(client: client);
      final remoteResult = await service.register(
        username: username,
        password: password,
        fullName: 'Administrator',
        storeName: storeName,
        requestId: requestId,
      );
      final usersBefore = await BusinessSqliteStore.readUsers(fixture.database);
      final identityBefore = fixture.store.runtime.identity.toJson();
      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER t01c_sec013_reject_owner_projection
        BEFORE INSERT ON app_users
        WHEN NEW.username = 'sec013owner'
        BEGIN SELECT RAISE(ABORT, 'T01C SEC-013 local owner projection failure'); END
      ''');
      try {
        await expectLater(
          fixture.store.security.recoverOnlineStoreOwnerIdentity(
            storeId: remoteResult.storeId,
            branchId: remoteResult.branchId,
            storeName: remoteResult.storeName,
            username: username,
            password: password,
            activateUser: false,
            recoveryRequestId: requestId,
          ),
          throwsA(predicate<Object>((error) => error.toString().contains(
              'T01C SEC-013 local owner projection failure'))),
        );
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER t01c_sec013_reject_owner_projection',
        );
      }
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(await BusinessSqliteStore.readUsers(fixture.database), usersBefore);
      expect(LocalDatabaseService.getString('active_user_v1'), isNull);
      expect(LocalDatabaseService.getString(AccountAuthCache.key), isNull);
      expect(
        await AccountAuthCache.pendingRegistrationRequestId(
          username: username,
          storeName: storeName,
        ),
        requestId,
      );

      final replay = await service.register(
        username: username,
        password: password,
        fullName: 'Administrator',
        storeName: storeName,
        requestId: requestId,
      );
      await fixture.store.security.recoverOnlineStoreOwnerIdentity(
        storeId: replay.storeId,
        branchId: replay.branchId,
        storeName: replay.storeName,
        username: username,
        password: password,
        activateUser: false,
        recoveryRequestId: requestId,
      );
      await AccountAuthService.cacheOnlineResult(replay, mode: 'registered_local');
      await AccountAuthCache.clearPendingRegistrationRequestId(
        username: username,
        storeName: storeName,
        requestId: requestId,
      );
      expect(remoteProvisionCount, 1);
      expect((await BusinessSqliteStore.readUsers(fixture.database)).length, 1);
      expect(LocalDatabaseService.getString(AccountAuthCache.key), isNotNull);
      expect(
        await AccountAuthCache.pendingRegistrationRequestId(
          username: username,
          storeName: storeName,
        ),
        isNot(requestId),
      );
    },
  );
}
