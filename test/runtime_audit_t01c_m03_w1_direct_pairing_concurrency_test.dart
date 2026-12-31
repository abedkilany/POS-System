import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Direct pairing UI suppresses a second create while the first request is pending',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
        ),
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w1-pair-concurrency-owner',
          fullName: 'M03 Direct pairing concurrency owner',
          username: 'm03-pair-concurrency-owner',
          passwordHash: '',
          roleId: 'm03-w1-pair-concurrency-owner',
        ),
        currentRole: 'm03-w1-pair-concurrency-owner',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
          AppPermission.syncManage,
        },
        rememberLogin: false,
      );
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://m03-pair-concurrency.example',
      ).save();

      final pairingResponse = Completer<http.Response>();
      final createRequests = <http.Request>[];
      final client = MockClient((request) async {
        if (request.url.path == '/api/sync/entitlement') {
          return http.Response('{"directSyncEnabled":true}', 200);
        }
        if (request.url.path == '/api/sync/pairing/create') {
          createRequests.add(request);
          return pairingResponse.future;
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
        await tester.tap(createButton);
        await tester.pump();

        expect(createRequests, hasLength(1));
        expect(tester.widget<OutlinedButton>(createButton).onPressed, isNull);
        await tester.tap(createButton);
        await tester.pump();
        expect(createRequests, hasLength(1));

        pairingResponse.complete(http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'code': 'M03CONCURRENTCODE42',
            'expiresAt': DateTime.utc(2099, 1, 2).toIso8601String(),
          }),
          200,
        ));
        await tester.pumpAndSettle();
        expect(createRequests, hasLength(1));
        expect(
          LocalDatabaseService.getString('direct_pairing_code_v1'),
          'M03CONCURRENTCODE42',
        );
      }, () => client);
    },
  );
}
