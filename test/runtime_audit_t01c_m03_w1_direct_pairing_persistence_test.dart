import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Direct pairing code action persists the server-issued code and expiry',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('m03-pair-restart-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final databaseFile = File('${directory.path}/app.sqlite');
      final fixture =
          (await tester.runAsync(() => M03Fixture.open(file: databaseFile)))!;
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
        ),
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w1-direct-pairing-owner',
          fullName: 'M03 Direct pairing owner',
          username: 'm03-direct-pairing-owner',
          passwordHash: '',
          roleId: 'm03-w1-direct-pairing-owner',
        ),
        currentRole: 'm03-w1-direct-pairing-owner',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
          AppPermission.syncManage,
        },
        rememberLogin: false,
      );
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://m03-direct.example',
      ).save();

      final expiry = DateTime.utc(2099, 1, 2, 3, 4, 5);
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/api/sync/entitlement') {
          return http.Response(
            '{"directSyncEnabled":true}',
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        if (request.url.path == '/api/sync/pairing/create') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'code': 'M03PAIRINGCODE42',
              'expiresAt': expiry.toIso8601String(),
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        return http.Response('unexpected route', 404);
      });

      m03UseWideView(tester);
      await http.runWithClient(() async {
        await tester.pumpWidget(m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )));
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        await tester.tap(find.text(tr.text('sync')));
        await tester.pumpAndSettle();
        final createButton = find.widgetWithText(
          OutlinedButton,
          'Direct pairing code',
        );
        expect(createButton, findsOneWidget);
        await tester.tap(createButton);
        await tester.pumpAndSettle();

        final pairingRequest = requests.singleWhere(
          (request) => request.url.path == '/api/sync/pairing/create',
        );
        expect(pairingRequest.method, 'POST');
        expect(
          jsonDecode(pairingRequest.body),
          containsPair('transport', 'direct'),
        );
        final savedDirectSettings = jsonDecode(
          LocalDatabaseService.getString(DirectSyncSettings.storageKey)!,
        ) as Map<String, dynamic>;
        expect(savedDirectSettings['apiBaseUrl'], 'https://m03-direct.example');
        expect(savedDirectSettings['setupComplete'], isTrue);
        expect(
          LocalDatabaseService.getString('direct_pairing_code_v1'),
          'M03PAIRINGCODE42',
        );
        expect(
          LocalDatabaseService.getString('direct_pairing_expires_at_v1'),
          expiry.toIso8601String(),
        );
        expect(find.text('M03PAIRINGCODE42'), findsWidgets);
      }, () => client);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      final reopenedFixture = (await tester
          .runAsync(() => M03Fixture.open(file: databaseFile)))!;
      expect(
        LocalDatabaseService.getString('direct_pairing_code_v1'),
        'M03PAIRINGCODE42',
      );
      expect(
        LocalDatabaseService.getString('direct_pairing_expires_at_v1'),
        expiry.toIso8601String(),
      );
      await tester.runAsync(reopenedFixture.close);
    },
  );
}
