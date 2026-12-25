import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-013-FA-01 successful control-plane registration with local identity write failure leaves split state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const oldStoreId = 'ST-PHASE5';
      const newStoreId = 'ST-REGISTERFAIL01';
      const newBranchId = 'BR-REGISTERFAIL01';
      var registrationRequests = 0;
      final client = MockClient((request) async {
        registrationRequests += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/register');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'accountId': 'm02-w1-register-failure-account',
            'storeId': newStoreId,
            'branchId': newBranchId,
            'username': 'register_failure_owner',
            'storeName': 'Register Failure Shop',
            'loginName': 'register_failure_owner@register-failure-shop',
            'accountType': 'store_owner',
            'accountToken': 'm02-w1-register-failure-token',
            'refreshToken': 'm02-w1-register-failure-refresh',
            'subscriptionStatus': 'trial',
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w1-register-local-failure.invalid',
      ).save();

      final oldIdentityRow = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('app_identity_v1'),
        ],
      ).getSingle();
      final oldIdentity = jsonDecode(oldIdentityRow.read<String>('value'))
          as Map<String, dynamic>;
      final oldIdentityMirrorRow = await database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('app_identity_v1'),
        ],
      ).getSingle();
      final oldIdentityModel = AppIdentity.fromJson(oldIdentity);
      const trigger = 'audit_m02_w1_reject_registration_identity_write';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON settings
        WHEN NEW.key = 'app_identity_v1'
        BEGIN
          SELECT RAISE(ABORT, 'injected registration identity persistence failure');
        END;
      ''');

      try {
        await Future<void>.delayed(const Duration(milliseconds: 2));
        await http.runWithClient(() async {
          final result = await AccountAuthService().register(
            username: 'register_failure_owner',
            password: 'RegisterFailurePass123',
            fullName: 'Administrator',
            storeName: 'register-failure-shop',
          );
          expect(result.ok, isTrue);
          final authCache = await AccountAuthService.cacheOnlineResult(
            result,
            mode: 'registered_local',
          );
          expect(authCache.accountToken, 'm02-w1-register-failure-token');
          await expectLater(
            store.security.recoverOnlineStoreOwnerIdentity(
              storeId: result.storeId,
              branchId: result.branchId,
              storeName: result.storeName,
              username: 'register_failure_owner',
              password: 'RegisterFailurePass123',
              activateUser: false,
            ),
            throwsA(anything),
          );
        }, () => client);

        final durableIdentityRow = await database.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: const <Variable<Object>>[
            Variable<String>('app_identity_v1'),
          ],
        ).getSingle();
        final durableIdentity = jsonDecode(
          durableIdentityRow.read<String>('value'),
        ) as Map<String, dynamic>;
        final durableIdentityMirror = await database.customSelect(
          'SELECT value FROM local_key_values WHERE key = ?',
          variables: const <Variable<Object>>[
            Variable<String>('app_identity_v1'),
          ],
        ).getSingle();
        final durableUsers = await BusinessSqliteStore.readUsers(database);

        expect(registrationRequests, 1);
        expect(store.runtime.identity.storeId, newStoreId);
        expect(store.runtime.identity.branchId, newBranchId);
        expect(
          store.runtime.identity.updatedAt.isAfter(oldIdentityModel.updatedAt),
          isTrue,
        );
        expect(durableIdentity['storeId'], oldIdentity['storeId'] ?? oldStoreId);
        expect(durableIdentity['branchId'], oldIdentity['branchId']);
        expect(durableIdentity['updatedAt'], oldIdentity['updatedAt']);
        expect(
          durableIdentityMirror.read<String>('value'),
          oldIdentityMirrorRow.read<String>('value'),
        );
        expect(
          durableUsers.any((user) => user.username == 'register_failure_owner'),
          isFalse,
        );
        expect(AccountAuthCache.load()?.accountToken,
            'm02-w1-register-failure-token');
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }

      await store.runtime.reloadAllAfterDatabaseChange();
      expect(store.runtime.identity.storeId, oldStoreId);
      expect(AccountAuthCache.load()?.accountToken,
          'm02-w1-register-failure-token');
    },
  );
}
