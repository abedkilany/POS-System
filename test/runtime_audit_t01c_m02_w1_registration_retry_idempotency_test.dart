import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-013-RI-01 repeated registration result retains one local owner',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      var registrationCalls = 0;
      final registrationBodies = <Map<String, dynamic>>[];
      final registrationHeaders = <Map<String, String>>[];
      final service = AccountAuthService(
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/auth/register');
          registrationCalls += 1;
          registrationBodies.add(
            jsonDecode(request.body) as Map<String, dynamic>,
          );
          registrationHeaders.add(request.headers);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ok': true,
              'accountId': 'account-retry-01',
              'storeId': 'ST-RETRYREG01',
              'branchId': 'BR-RETRYREG01',
              'username': 'retry_owner',
              'storeName': 'Retry Registration Shop',
              'loginName': 'retry_owner@retry-registration-shop',
              'accountType': 'store_owner',
              'subscriptionStatus': 'trial',
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }),
      );

      Future<void> submitAndApply() async {
        final result = await service.register(
          username: 'retry_owner',
          password: 'RetryOwnerPass123',
          fullName: 'Retry Owner',
          storeName: 'Retry Registration Shop',
        );
        expect(result.ok, isTrue);
        final cached = await AccountAuthService.cacheOnlineResult(
          result,
          mode: 'registered_local',
        );
        expect(cached.accountId, result.accountId);
        expect(AccountAuthCache.load()?.accountId, result.accountId);
        await store.security.recoverOnlineStoreOwnerIdentity(
          storeId: result.storeId,
          branchId: result.branchId,
          storeName: result.storeName,
          username: result.username,
          password: 'RetryOwnerPass123',
          activateUser: false,
        );
      }

      await submitAndApply();
      final firstOwner = store.security.users.singleWhere(
        (user) => user.username == 'retry_owner',
      );
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await submitAndApply();
      expect(registrationCalls, 2);
      expect(registrationHeaders, hasLength(2));
      for (final headers in registrationHeaders) {
        expect(headers.keys, isNot(contains('idempotency-key')));
        expect(headers.keys, isNot(contains('x-idempotency-key')));
        expect(headers.keys, isNot(contains('x-request-id')));
      }
      expect(registrationBodies, <Map<String, dynamic>>[
        <String, dynamic>{
          'username': 'retry_owner',
          'password': 'RetryOwnerPass123',
          'fullName': 'Retry Owner',
          'storeName': 'retry registration shop',
          'trialDays': 14,
        },
        <String, dynamic>{
          'username': 'retry_owner',
          'password': 'RetryOwnerPass123',
          'fullName': 'Retry Owner',
          'storeName': 'retry registration shop',
          'trialDays': 14,
        },
      ]);
      expect(store.runtime.identity.storeId, 'ST-RETRYREG01');
      expect(
        store.security.users.where((user) => user.username == 'retry_owner'),
        hasLength(1),
      );
      expect(
        store.security.users
            .singleWhere((user) => user.username == 'retry_owner')
            .id,
        firstOwner.id,
      );
      final secondOwner = store.security.users
          .singleWhere((user) => user.username == 'retry_owner');
      expect(secondOwner.passwordHash, isNot(firstOwner.passwordHash));
      expect(secondOwner.updatedAt.isAfter(firstOwner.updatedAt), isTrue);
      expect(AccountAuthCache.load()?.accountId, 'account-retry-01');
      final durableOwners = await BusinessSqliteStore.readUsers(database);
      expect(
        durableOwners.where((user) => user.username == 'retry_owner'),
        hasLength(1),
      );
      expect(
        durableOwners
            .singleWhere((user) => user.username == 'retry_owner')
            .id,
        firstOwner.id,
      );
    },
  );
}
