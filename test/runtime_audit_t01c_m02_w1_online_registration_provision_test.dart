import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'M02-W1 online registration result provisions a local owner without session',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      Map<String, dynamic>? registrationRequest;
      final service = AccountAuthService(
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/auth/register');
          registrationRequest =
              jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ok': true,
              'accountId': 'account-registration-01',
              'storeId': 'ST-REGISTRATION01',
              'branchId': 'BR-REGISTRATION01',
              'username': 'registered_owner',
              'storeName': 'Registered Shop',
              'loginName': 'registered_owner@registered-shop',
              'accountType': 'store_owner',
              'accountToken': 'registration-account-token',
              'refreshToken': 'registration-refresh-token',
              'subscriptionStatus': 'trial',
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }),
      );

      final result = await service.register(
        username: ' REGISTERED_OWNER ',
        password: 'NewOwnerPass123',
        fullName: ' Administrator ',
        storeName: ' Registered-Shop ',
      );
      expect(result.ok, isTrue);
      expect(registrationRequest, <String, dynamic>{
        'username': 'registered_owner',
        'password': 'NewOwnerPass123',
        'fullName': 'Administrator',
        'storeName': 'registered-shop',
        'trialDays': 14,
      });

      await store.security.recoverOnlineStoreOwnerIdentity(
        storeId: result.storeId,
        branchId: result.branchId,
        storeName: result.storeName,
        username: result.username,
        password: 'NewOwnerPass123',
        activateUser: false,
      );
      expect(store.runtime.identity.storeId, 'ST-REGISTRATION01');
      expect(store.runtime.identity.branchId, 'BR-REGISTRATION01');
      expect(store.runtime.identity.syncMode, SyncMode.localOnly);
      expect(store.security.activeUser, isNull);
      expect(await store.security.login('registered_owner', 'NewOwnerPass123'),
          isTrue);

      final persistedUsers = await BusinessSqliteStore.readUsers(database);
      final persistedOwner = persistedUsers.singleWhere(
        (user) => user.username == 'registered_owner',
      );
      expect(persistedOwner.roleId, 'admin');
      expect(persistedOwner.passwordHash, isNot('NewOwnerPass123'));
      expect(
        persistedOwner.passwordHash,
        store.security.storeOwnerUser!.passwordHash,
      );

      // AUD-T01C-M02-W1-SEC-013-R-01: registration identity and owner state survive a fresh SQLite/AppStore reopen.
      await store.security.logout();
      await support.shutdownPhase5SqliteStoreForTesting();
      final reopenedStatus =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(reopenedStatus.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();
      final restarted = AppStore();
      addTearDown(() async {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      });
      await restarted.runtime.initialize(hydrateHeavyData: false);
      await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);

      expect(restarted.runtime.identity.storeId, 'ST-REGISTRATION01');
      expect(restarted.runtime.identity.branchId, 'BR-REGISTRATION01');
      expect(restarted.runtime.identity.syncMode, SyncMode.localOnly);
      expect(restarted.security.activeUser, isNull);
      expect(restarted.security.hasLocalAdminUser, isTrue);
      expect(
        await restarted.security.login('registered_owner', 'NewOwnerPass123'),
        isTrue,
      );
    },
  );
}
