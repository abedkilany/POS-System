import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/security/login_gate_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _storeWithoutLocalOwner() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(const <String, Object>{});
  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final secureStorage = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async {
    switch (call.method) {
      case 'read':
        return secureStorage[call.arguments['key'] as String];
      case 'write':
        secureStorage[call.arguments['key'] as String] =
            call.arguments['value'] as String? ?? '';
        return null;
      case 'delete':
        secureStorage.remove(call.arguments['key'] as String);
        return null;
      case 'containsKey':
        return secureStorage.containsKey(call.arguments['key'] as String);
      case 'readAll':
        return secureStorage;
      case 'deleteAll':
        secureStorage.clear();
        return null;
      default:
        return null;
    }
  });
  addTearDown(() => TestDefaultBinaryMessengerBinding.instance
      .defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, null));

  LocalDatabaseService.clearInMemoryStoreForTesting();
  await support.shutdownPhase5SqliteStoreForTesting();
  await LocalDatabaseService.resetForTesting();
  await SqliteMigrationManager.initializeFreshSqlite();
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
  await SqliteMigrationManager.database!.initializeFoundation();

  final store = AppStore();
  await store.runtime.initialize();
  await store.runtime.ensureHeavyDataLoaded(failOnError: true);
  return store;
}

void main() {
  testWidgets(
    'AUD-T01C-M02-W1-SEC-013-C-01 pending registration disables duplicate submission',
    (tester) async {
      final store = await _storeWithoutLocalOwner();
      addTearDown(() async {
        await store.runtime.prepareForShutdown();
        store.dispose();
        await support.shutdownPhase5SqliteStoreForTesting();
      });

      final responseGate = Completer<void>();
      final requestStarted = Completer<void>();
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/register');
        if (!requestStarted.isCompleted) requestStarted.complete();
        await responseGate.future;
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': false,
            'message': 'Store registration is not authorized.',
          }),
          403,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w1-register-overlap.invalid',
      ).save();

      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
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
        ));
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(tester.element(find.byType(LoginGatePage)));
        await tester.tap(find.text(tr.text('register')));
        await tester.pumpAndSettle();

        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'Overlap Shop');
        await tester.enterText(fields.at(1), 'overlap_owner');
        await tester.enterText(fields.at(2), 'ValidOwnerPass123');
        await tester.enterText(fields.at(3), 'ValidOwnerPass123');
        final submit = find.widgetWithText(
          FilledButton,
          tr.text('register_admin'),
        );
        await tester.tap(submit);
        await tester.pump();
        await requestStarted.future;

        final pendingSubmit = tester.widget<FilledButton>(submit);
        expect(pendingSubmit.onPressed, isNull);
        await tester.tap(submit);
        await tester.pump();
        expect(requestCount, 1);
        expect(store.security.hasLocalAdminUser, isFalse);

        responseGate.complete();
        await tester.pumpAndSettle();
        expect(requestCount, 1);
        expect(store.security.hasLocalAdminUser, isFalse);
        expect(AccountAuthCache.load(), isNull);
      }, () => client);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W1-SEC-013-P-01 denied online registration does not provision a local owner',
    (tester) async {
      final store = await _storeWithoutLocalOwner();
      addTearDown(() async {
        await store.runtime.prepareForShutdown();
        store.dispose();
        await support.shutdownPhase5SqliteStoreForTesting();
      });
      final initialIdentity = store.runtime.identity;
      expect(store.security.hasLocalAdminUser, isFalse);
      var requestCount = 0;
      Map<String, dynamic>? requestBody;
      final client = MockClient((request) async {
        requestCount += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/register');
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': false,
            'message': 'Store registration is not authorized.',
          }),
          403,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w1-register-denied.invalid',
      ).save();

      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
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
        ));
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(tester.element(find.byType(LoginGatePage)));
        await tester.tap(find.text(tr.text('register')));
        await tester.pumpAndSettle();

        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'Authorized Shop');
        await tester.enterText(fields.at(1), 'authorized_owner');
        await tester.enterText(fields.at(2), 'ValidOwnerPass123');
        await tester.enterText(fields.at(3), 'ValidOwnerPass123');
        await tester.tap(find.widgetWithText(
          FilledButton,
          tr.text('register_admin'),
        ));
        await tester.pumpAndSettle();

        expect(requestCount, 1);
        expect(requestBody?['username'], 'authorized_owner');
        expect(requestBody?['storeName'], 'authorized-shop');
        expect(store.runtime.identity, initialIdentity);
        expect(store.security.hasLocalAdminUser, isFalse);
        expect(AccountAuthCache.load(), isNull);
        expect(
          find.textContaining('Store registration is not authorized.'),
          findsOneWidget,
        );
      }, () => client);
    },
  );
}
