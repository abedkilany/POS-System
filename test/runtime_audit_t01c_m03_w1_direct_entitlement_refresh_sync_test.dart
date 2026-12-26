import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Settings sync entry refreshes account entitlement before enabling Direct',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(syncMode: SyncMode.directConnected),
      );
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://m03-w1-direct-entitlement.example',
      ).save();
      await AccountAuthCache.save(AccountAuthCache(
        mode: 'login',
        accountId: 'm03-w1-entitlement-account',
        storeId: fixture.store.runtime.identity.storeId,
        branchId: fixture.store.runtime.identity.branchId,
        subscriptionStatus: 'trial',
        accountToken: 'm03-w1-old-account-token',
        refreshToken: 'm03-w1-refresh-token',
        directSyncEnabled: false,
      ));

      final sessionRequests = <http.Request>[];
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/session') {
          sessionRequests.add(request);
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'accountId': 'm03-w1-entitlement-account',
              'storeId': fixture.store.runtime.identity.storeId,
              'branchId': fixture.store.runtime.identity.branchId,
              'subscriptionStatus': 'active',
              'accountToken': 'm03-w1-refreshed-account-token',
              'refreshToken': 'm03-w1-next-refresh-token',
              'directSyncEnabled': true,
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }
        return http.Response('unexpected route ${request.url.path}', 404);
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
        final tr = AppLocalizations.of(
          tester.element(find.byType(SettingsPage)),
        );
        await tester.tap(find.text(tr.text('sync')));
        await tester.pumpAndSettle();

        expect(sessionRequests, hasLength(1));
        final request = sessionRequests.single;
        expect(request.method, 'POST');
        expect(jsonDecode(request.body), <String, Object?>{
          'refreshToken': 'm03-w1-refresh-token',
        });
        expect(AccountAuthCache.load()?.accountToken,
            'm03-w1-refreshed-account-token');
        expect(AccountAuthCache.load()?.refreshToken,
            'm03-w1-next-refresh-token');
        expect(AccountAuthCache.load()?.directSyncEnabled, isTrue);

        final directTile = find.ancestor(
          of: find.text('Direct'),
          matching: find.byType(ExpansionTile),
        );
        final directSwitch = find.descendant(
          of: directTile,
          matching: find.byType(Switch),
        );
        expect(directSwitch, findsOneWidget);
        expect(tester.widget<Switch>(directSwitch).value, isTrue);
        expect(tester.widget<Switch>(directSwitch).onChanged, isNotNull);
      }, () => client);
      await fixture.close();
    },
  );
}
