// T02 targeted integration: 76a98671b4a0fd30240d7bee1ef880d71d942d31
// Original witness: test/runtime_audit_w16_security_accounts_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/store_bootstrap_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/main.dart' as ventio_entry;
import 'package:ventio/features/account/store_account_dashboard_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<bool> _authorize(AppStore store, String action) =>
    store.security.authorizeSensitiveAction(
      action: action,
      password: 'OwnerPass123',
    );

Future<void> _reopenValidatedSqlite() async {
  final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  expect(status.sqliteFoundationReady, isTrue);
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
}

void main() {
  group('W16 account behavior', () {
    late AppStore store;

    setUp(() async {
      store = await support.readyPhase5SqliteStore();
    });

    tearDown(support.shutdownPhase5SqliteStoreForTesting);


    // AUD-T01C-M02-W3-SEC-001-X-01
    test('AUD-T01C-W16-SEC-001 first bootstrap persists identity and owner across SQLite reopen', () async {
      // AUD-T01C-W16-SEC-001-RESTART: successful initial setup survives a fresh store.
      await LocalDatabaseService.setString(BusinessSqliteStore.usersKey, '[]');
      await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.usersKey);
      expect(store.security.users, isEmpty);

      await StoreBootstrapService.completeInitialAdminSetup(
        store,
        fullName: 'First Bootstrap Owner',
        username: 'first_bootstrap_owner',
        password: 'FirstBootstrapPass123',
        requestId: 'w16-bootstrap-cross-module-001',
      );
      final created = store.security.users.single;
      final identityAfterSetup = store.runtime.identity;
      expect(store.security.activeUser?.id, created.id);
      expect(created.username, 'first_bootstrap_owner');
      expect(identityAfterSetup.deviceRole, DeviceRole.host);
      expect(
        (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
            .singleWhere((item) => item.id == created.id)
            .passwordHash,
        isNot('FirstBootstrapPass123'),
      );
      final db = SqliteMigrationManager.database!;
      final durableIdentityRows = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).get();
      final compatibilityIdentityRows = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
      ).get();
      expect(durableIdentityRows, hasLength(1));
      expect(compatibilityIdentityRows, hasLength(1));
      final durableIdentity = AppIdentity.fromJson(
        (jsonDecode(durableIdentityRows.single.read<String>('value')) as Map)
            .cast<String, dynamic>(),
      );
      final compatibilityIdentity = AppIdentity.fromJson(
        (jsonDecode(
          compatibilityIdentityRows.single.read<String>('value'),
        ) as Map)
            .cast<String, dynamic>(),
      );
      expect(durableIdentity.toJson(), identityAfterSetup.toJson());
      expect(compatibilityIdentity.toJson(), identityAfterSetup.toJson());
      final durableOwnerRows = await db.customSelect(
        'SELECT username, full_name, password_hash, role_id '
        'FROM app_users WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).get();
      expect(durableOwnerRows, hasLength(1));
      expect(durableOwnerRows.single.read<String>('username'),
          'first_bootstrap_owner');
      expect(durableOwnerRows.single.read<String>('full_name'),
          'First Bootstrap Owner');
      expect(durableOwnerRows.single.read<String>('password_hash'),
          isNot('FirstBootstrapPass123'));
      final durableAdminRole = (await BusinessSqliteStore.readRoles(db))
          .singleWhere((role) => role.id == 'admin');
      expect(durableAdminRole.name, 'Admin');
      expect(durableAdminRole.isSystem, isTrue);
      expect(store.security.roleById('admin')?.id, durableAdminRole.id);

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final restarted = AppStore();
      try {
        await restarted.runtime.initialize();
        expect(
          restarted.runtime.identity.toJson(),
          identityAfterSetup.toJson(),
        );
        final persisted = restarted.security.users.single;
        expect(persisted.id, created.id);
        expect(persisted.username, 'first_bootstrap_owner');
        expect(persisted.fullName, 'First Bootstrap Owner');
        expect(await restarted.security.login('FIRST_BOOTSTRAP_OWNER', 'FirstBootstrapPass123'), isTrue);
      } finally {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      }
    });





























    testWidgets('AUD-T01C-W16-AUX-080 main startup migrates legacy secrets after SQLite reopen', (tester) async {
      final legacy = <String, Object?>{
        'mode': 'account',
        'accountId': 'w16-main-restart-account',
        'storeId': 'ST-W16MAINRESTART',
        'branchId': 'BR-W16MAINRESTART',
        'subscriptionStatus': 'active',
        'accountType': 'store_owner',
        'adminToken': 'main-restart-admin-token',
        'accountToken': 'main-restart-account-token',
        'refreshToken': 'main-restart-refresh-token',
      };
      await LocalDatabaseService.setString(AccountAuthCache.key, jsonEncode(legacy));

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      await ventio_entry.main();
      await tester.pump();
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline)) {
          final safeJson = LocalDatabaseService.getString(AccountAuthCache.key);
          final adminToken =
              LocalDatabaseService.getSecureString('account_auth_admin_token_v1');
          final accountToken =
              LocalDatabaseService.getSecureString('account_auth_account_token_v1');
          final refreshToken =
              LocalDatabaseService.getSecureString('account_auth_refresh_token_v1');
          if (safeJson != null &&
              !safeJson.contains('main-restart-account-token') &&
              adminToken == 'main-restart-admin-token' &&
              accountToken == 'main-restart-account-token' &&
              refreshToken == 'main-restart-refresh-token') {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });

      final safeJson =
          jsonDecode(LocalDatabaseService.getString(AccountAuthCache.key)!) as Map;
      expect(safeJson.containsKey('adminToken'), isFalse);
      expect(safeJson.containsKey('accountToken'), isFalse);
      expect(safeJson.containsKey('refreshToken'), isFalse);
      expect(
        LocalDatabaseService.getSecureString('account_auth_admin_token_v1'),
        'main-restart-admin-token',
      );
      expect(
        LocalDatabaseService.getSecureString('account_auth_account_token_v1'),
        'main-restart-account-token',
      );
      expect(
        LocalDatabaseService.getSecureString('account_auth_refresh_token_v1'),
        'main-restart-refresh-token',
      );
      expect(AccountAuthCache.load()?.accountToken, 'main-restart-account-token');
      await tester.pumpWidget(const SizedBox.shrink());
    });



    testWidgets('AUD-T01C-W16-SEC-012 AUD-T01C-M02-W3-SEC-012-PHYSICAL owner password UI authorizes before remote and local update', (tester) async {
      // AUD-T01C-W16-SEC-012-CROSS: a remote success updates the matching local owner.
      // AUD-T01C-W16-SEC-012-PERMISSION-DENIAL: wrong current password makes no remote request.
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var requestCount = 0;
      Map<String, dynamic>? receivedBody;
      final client = MockClient((request) async {
        requestCount += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/account/change-password');
        expect(request.headers['authorization'], 'Bearer w16-account-token');
        receivedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'ok': true,
            'message': 'Password updated',
            'accountType': 'store_owner',
            'storeId': 'ST-PHASE5',
            'branchId': 'BR-PHASE5',
            'username': 'owner',
            'accountToken': 'w16-rotated-token',
            'refreshToken': 'w16-new-refresh',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w16-account.invalid',
      ).save();
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'account',
        accountId: 'w16-account',
        storeId: 'ST-PHASE5',
        branchId: 'BR-PHASE5',
        subscriptionStatus: 'active',
        username: 'owner',
        loginName: 'owner@w16',
        accountType: 'store_owner',
        accountToken: 'w16-account-token',
        refreshToken: 'w16-refresh',
      ));
      final cache = AccountAuthCache.load()!;
      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en'), Locale('ar')],
          home: StoreAccountDashboardPage(
            store: store,
            cache: cache,
            hasStoreIdentity: true,
            hasLocalStoreData: true,
            canRecoverStoreData: false,
            onRecoverStoreIdentity: () {},
            onRecoverStoreData: () async {},
            onLogout: () async {},
            onLocaleChanged: (_) {},
          ),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, 'Account Settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Change password'));
        await tester.pumpAndSettle();
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'WrongOwnerPassword');
        await tester.enterText(fields.at(1), 'OwnerChanged987');
        await tester.enterText(fields.at(2), 'OwnerChanged987');
        await tester.tap(find.widgetWithText(FilledButton, 'Save password'));
        await tester.pumpAndSettle();
        expect(requestCount, 0);
        expect(await store.security.verifyAdminPassword('OwnerPass123'), isTrue);

        await tester.enterText(fields.at(0), 'OwnerPass123');
        await tester.tap(find.widgetWithText(FilledButton, 'Save password'));
        await tester.pumpAndSettle();
        expect(requestCount, 1);
        expect(receivedBody?['currentPassword'], 'OwnerPass123');
        expect(receivedBody?['newPassword'], 'OwnerChanged987');
        expect(await store.security.login('owner', 'OwnerPass123'), isFalse);
        expect(await store.security.login('owner', 'OwnerChanged987'), isTrue);
        final durableOwnerBeforeReopen =
            (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
                .singleWhere((user) => user.username == 'owner');
        expect(durableOwnerBeforeReopen.passwordHash, isNot('OwnerChanged987'));
        final expectedPersistedHash = durableOwnerBeforeReopen.passwordHash;

        await support.shutdownPhase5SqliteStoreForTesting();
        await _reopenValidatedSqlite();
        final restarted = AppStore();
        try {
          await restarted.runtime.initialize();
          await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
          expect(await restarted.security.login('owner', 'OwnerPass123'), isFalse);
          expect(await restarted.security.login('owner', 'OwnerChanged987'), isTrue);
          final durableOwner = (await BusinessSqliteStore.readUsers(
            SqliteMigrationManager.database!,
          )).singleWhere((user) => user.username == 'owner');
          expect(durableOwner.passwordHash, isNot('OwnerChanged987'));
          expect(durableOwner.passwordHash, expectedPersistedHash);
        } finally {
          await restarted.runtime.prepareForShutdown();
          restarted.dispose();
        }
      }, () => client);
    });

  });
}
