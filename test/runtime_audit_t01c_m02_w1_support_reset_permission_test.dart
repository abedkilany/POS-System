import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/features/security/login_gate_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-SEC-010-C-01 pending support reset disables duplicate submission',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.logout();
      final responseGate = Completer<void>();
      final requestStarted = Completer<void>();
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/password-reset');
        if (!requestStarted.isCompleted) requestStarted.complete();
        await responseGate.future;
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': false,
            'message': 'Reset code is invalid or expired.',
          }),
          403,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w1-reset-overlap.invalid',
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
        await tester.enterText(fields.at(0), 'owner@phase5-store');
        await tester.enterText(fields.at(1), 'concurrent-reset-code');
        await tester.enterText(fields.at(2), 'NewSupportPass123');
        await tester.enterText(fields.at(3), 'NewSupportPass123');
        await tester.tap(find.descendant(
          of: dialog,
          matching: find.widgetWithText(
            FilledButton,
            tr.text('password_reset_submit'),
          ),
        ));
        await tester.pump();
        await requestStarted.future;

        expect(find.byType(AlertDialog), findsNothing);
        final forgotPassword = find.text(tr.text('forgot_password'));
        expect(tester.widget<TextButton>(forgotPassword).onPressed, isNull);
        await tester.tap(forgotPassword);
        await tester.pump();
        expect(requestCount, 1);

        responseGate.complete();
        await tester.pumpAndSettle();
        expect(requestCount, 1);
        expect(await store.security.login('owner', 'OwnerPass123'), isTrue);
        expect(await store.security.login('owner', 'NewSupportPass123'), isFalse);
      }, () => client);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W1-SEC-010-P-01 rejected support reset code preserves local credential',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.logout();
      var requestCount = 0;
      Map<String, dynamic>? requestBody;
      final client = MockClient((request) async {
        requestCount += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/password-reset');
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': false,
            'message': 'Reset code is invalid or expired.',
          }),
          403,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w1-support-reset.invalid',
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
        await tester.enterText(fields.at(0), 'owner@phase5-store');
        await tester.enterText(fields.at(1), 'denied-code');
        await tester.enterText(fields.at(2), 'NewSupportPass123');
        await tester.enterText(fields.at(3), 'NewSupportPass123');
        await tester.tap(find.descendant(
          of: dialog,
          matching: find.widgetWithText(FilledButton, tr.text('password_reset_submit')),
        ));
        await tester.pumpAndSettle();

        expect(requestCount, 1);
        expect(requestBody?['loginName'], 'owner@phase5-store');
        expect(requestBody?['resetCode'], 'DENIED-CODE');
        expect(requestBody?['newPassword'], 'NewSupportPass123');
        expect(await store.security.login('owner', 'OwnerPass123'), isTrue);
        expect(await store.security.login('owner', 'NewSupportPass123'), isFalse);
      }, () => client);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W1-SEC-011-P-01 backup reader cannot recover store identity',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.runtime.updateIdentityDuringSetup(
        store.runtime.identity.copyWith(hostDeviceId: ''),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w1-identity-recovery-reader',
          fullName: 'W1 Recovery Reader',
          username: 'w1-recovery-reader',
          passwordHash: '',
          roleId: 'w1-recovery-reader',
          extraPermissions: <String>{AppPermission.backupExport},
        ),
        currentRole: 'W1 Recovery Reader',
        permissions: <String>{AppPermission.backupExport},
        rememberLogin: false,
      );
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(
          body: SettingsPage(
            store: store,
            themeMode: ThemeMode.light,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      expect(store.runtime.identity.hostDeviceId, isEmpty);
      expect(store.security.hasPermission(AppPermission.backupManage), isFalse);

      final recoverIdentity = find.widgetWithText(
        OutlinedButton,
        tr.text('recover_store_identity'),
      );
      expect(recoverIdentity, findsOneWidget);
      expect(tester.widget<OutlinedButton>(recoverIdentity).onPressed, isNull);
    },
  );
}
