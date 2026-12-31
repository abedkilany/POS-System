import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/security/login_gate_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-SEC-010-N-01 accepted support reset updates the local owner',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.logout();
      Map<String, dynamic>? requestBody;
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/password-reset');
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'message': 'Password reset confirmed.',
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w1-support-reset-success.invalid',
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
        await tester.tap(find.text(tr.text('forgot_password')));
        await tester.pumpAndSettle();

        final dialog = find.byType(AlertDialog);
        final fields = find.descendant(of: dialog, matching: find.byType(TextField));
        await tester.enterText(fields.at(0), ' OWNER@PHASE5-STORE ');
        await tester.enterText(fields.at(1), ' w1-valid-reset ');
        await tester.enterText(fields.at(2), 'SupportChanged456');
        await tester.enterText(fields.at(3), 'SupportChanged456');
        await tester.tap(find.descendant(
          of: dialog,
          matching: find.widgetWithText(FilledButton, tr.text('password_reset_submit')),
        ));
        await tester.pumpAndSettle();

        expect(requestBody, <String, dynamic>{
          'loginName': 'owner@phase5-store',
          'resetCode': 'W1-VALID-RESET',
          'newPassword': 'SupportChanged456',
        });
        expect(await store.security.login('owner', 'OwnerPass123'), isFalse);
        expect(await store.security.login('owner', 'SupportChanged456'), isTrue);
        final persistedOwner = (await BusinessSqliteStore.readUsers(
          SqliteMigrationManager.database!,
        )).singleWhere((user) => user.username == 'owner');
        expect(persistedOwner.passwordHash, isNot('SupportChanged456'));
        expect(persistedOwner.passwordHash, store.security.storeOwnerUser!.passwordHash);
      }, () => client);
    },
  );
}
