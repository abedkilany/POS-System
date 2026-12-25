import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/security/login_gate_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-SEC-013-N-02 LoginGate registration provisions a durable owner without session',
    (tester) async {
      await support.readyPhase5SqliteStore();
      await support.shutdownPhase5SqliteStoreForTesting();
      final status =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(status.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();
      await SqliteMigrationManager.database!.customStatement(
        'DELETE FROM app_users',
      );
      final store = AppStore();
      addTearDown(() async {
        await store.runtime.prepareForShutdown();
        store.dispose();
      });
      await store.runtime.initialize(hydrateHeavyData: false);
      await store.runtime.ensureHeavyDataLoaded(failOnError: true);
      expect(store.security.hasLocalAdminUser, isFalse);

      final requests = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/register') {
          requests.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ok': true,
              'accountId': 'account-ui-registration-01',
              'storeId': 'ST-UIREGISTRATION01',
              'branchId': 'BR-UIREGISTRATION01',
              'username': 'ui_registered_owner',
              'storeName': 'UI Registered Shop',
              'loginName': 'ui_registered_owner@ui-registered-shop',
              'accountType': 'store_owner',
              'accountToken': 'ui-registration-account-token',
              'refreshToken': 'ui-registration-refresh-token',
              'subscriptionStatus': 'trial',
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        if (request.url.path == '/api/auth/logout') {
          return http.Response(
            jsonEncode(<String, dynamic>{'ok': true}),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode(<String, dynamic>{'ok': false, 'message': 'unexpected route'}),
          404,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
            home: LoginGatePage(
              store: store,
              child: const SizedBox.shrink(),
              onLocaleChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        final labels = AppLocalizations.of(
          tester.element(find.byType(LoginGatePage)),
        );
        await tester.tap(find.text(labels.text('register')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, labels.text('store_name')),
          'UI Registered Shop',
        );
        await tester.enterText(
          find.widgetWithText(TextField, labels.text('new_username')),
          ' UI_REGISTERED_OWNER ',
        );
        await tester.enterText(
          find.widgetWithText(TextField, labels.text('new_password')),
          'UiOwnerPass123',
        );
        await tester.enterText(
          find.widgetWithText(TextField, labels.text('confirm_password')),
          'UiOwnerPass123',
        );
        await tester.tap(find.text(labels.text('register_admin')));
        await tester.pumpAndSettle();

        expect(requests, hasLength(1));
        expect(requests.single, <String, dynamic>{
          'username': 'ui_registered_owner',
          'password': 'UiOwnerPass123',
          'fullName': 'Administrator',
          'storeName': 'ui-registered-shop',
          'trialDays': 14,
        });
        expect(store.runtime.identity.storeId, 'ST-UIREGISTRATION01');
        expect(store.runtime.identity.branchId, 'BR-UIREGISTRATION01');
        expect(store.runtime.identity.syncMode, SyncMode.localOnly);
        expect(store.security.activeUser, isNull);
        expect(store.security.hasLocalAdminUser, isTrue);
        expect(
          await store.security.login('ui_registered_owner', 'UiOwnerPass123'),
          isTrue,
        );
        final durableOwner = (await BusinessSqliteStore.readUsers(
          SqliteMigrationManager.database!,
        )).singleWhere((user) => user.username == 'ui_registered_owner');
        expect(durableOwner.roleId, 'admin');
        expect(durableOwner.passwordHash, store.security.storeOwnerUser!.passwordHash);
      }, () => client);
    },
  );
}
