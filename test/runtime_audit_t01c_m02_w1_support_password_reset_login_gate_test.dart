import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/security/login_gate_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-SEC-010-N-02 LoginGate support reset applies remote confirmation to durable owner',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.logout();
      final database = SqliteMigrationManager.database!;
      Map<String, dynamic>? remoteRequest;
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/password-reset');
        remoteRequest = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode(<String, dynamic>{'ok': true, 'message': 'reset'}),
          200,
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
        await tester.tap(find.text(labels.text('forgot_password')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, labels.text('account_login_name')),
          'OWNER@phase5-store',
        );
        await tester.enterText(
          find.widgetWithText(TextField, labels.text('password_reset_code')),
          'audit-reset-code',
        );
        await tester.enterText(
          find.widgetWithText(TextField, labels.text('account_new_password')),
          'GateResetPass123',
        );
        await tester.enterText(
          find.widgetWithText(
            TextField,
            labels.text('account_confirm_new_password'),
          ),
          'GateResetPass123',
        );
        await tester.tap(find.text(labels.text('password_reset_submit')));
        await tester.pumpAndSettle();

        expect(remoteRequest, <String, dynamic>{
          'loginName': 'owner@phase5-store',
          'resetCode': 'AUDIT-RESET-CODE',
          'newPassword': 'GateResetPass123',
        });
        expect(await store.security.login('owner', 'OwnerPass123'), isFalse);
        expect(await store.security.login('owner', 'GateResetPass123'), isTrue);
        final durableOwner = (await BusinessSqliteStore.readUsers(database))
            .singleWhere((user) => user.username == 'owner');
        expect(durableOwner.passwordHash, isNot('GateResetPass123'));
        expect(
          durableOwner.passwordHash,
          store.security.storeOwnerUser!.passwordHash,
        );
      }, () => client);
    },
  );
}
