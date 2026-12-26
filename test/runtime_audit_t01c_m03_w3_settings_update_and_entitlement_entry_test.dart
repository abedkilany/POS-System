import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M03 Settings update action fetches and rejects an incomplete manifest',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      AppUpdateService.status.value = const AppUpdateUiState();
      addTearDown(() {
        AppUpdateService.status.value = const AppUpdateUiState();
      });

      var manifestReads = 0;
      final client = MockClient((request) async {
        manifestReads++;
        expect(request.method, 'GET');
        expect(request.url.path, '/releases/latest.json');
        if (manifestReads == 1) {
          return http.Response(
            jsonEncode(<String, Object?>{
              'version': '99.0.0',
              'build': 9912,
              'windows': <String, Object?>{
                'url': 'https://updates.invalid/m03.exe',
                'sha256': 'aabbcc',
                'size': 7,
              },
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode(<String, Object?>{
            'version': '99.0.0',
            'build': 9912,
          }),
          200,
        );
      });
      addTearDown(client.close);

      await http.runWithClient(() async {
        await tester.pumpWidget(
          m03App(SettingsPage(
            store: fixture.store,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
          )),
        );
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(
          tester.element(find.byType(SettingsPage)),
        );
        await tester.tap(find.text(tr.text('about_ventio')).first);
        await tester.pumpAndSettle();
        final check = find.widgetWithText(
          FilledButton,
          tr.text('check_for_updates'),
        );
        expect(check, findsOneWidget);
        await tester.tap(check);
        await tester.pumpAndSettle();
        expect(manifestReads, 1);
        expect(AppUpdateService.status.value.latest?.version, '99.0.0');
        expect(AppUpdateService.status.value.lastError, isEmpty);

        AppUpdateService.status.value = const AppUpdateUiState();
        await tester.pumpAndSettle();
        final checkAgain = find.widgetWithText(
          FilledButton,
          tr.text('check_for_updates'),
        );
        expect(checkAgain, findsOneWidget);
        await tester.tap(checkAgain);
        await tester.pumpAndSettle();
        expect(manifestReads, 2);
        expect(AppUpdateService.status.value.latest, isNull);
        expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      }, () => client);
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'M03 Settings sync entry refreshes and persists Direct entitlement',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'login',
        accountId: 'm03-settings-entitlement-entry',
        storeId: 'ST-M03AUDIT',
        branchId: 'BR-M03AUDIT',
        subscriptionStatus: 'active',
        accountToken: 'm03-entry-account-before',
        refreshToken: 'm03-entry-refresh-token',
        directSyncEnabled: false,
      ));

      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/session');
        expect(
          jsonDecode(request.body),
          <String, Object?>{'refreshToken': 'm03-entry-refresh-token'},
        );
        return http.Response(
          '{"ok":true,"accountId":"m03-settings-entitlement-entry",'
          '"storeId":"ST-M03AUDIT","branchId":"BR-M03AUDIT",'
          '"subscriptionStatus":"active",'
          '"accountToken":"m03-entry-account-after",'
          '"refreshToken":"m03-entry-refresh-after",'
          '"directSyncEnabled":true}',
          200,
        );
      });
      addTearDown(client.close);

      await http.runWithClient(() async {
        await tester.pumpWidget(
          m03App(SettingsPage(
            store: fixture.store,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
          )),
        );
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(
          tester.element(find.byType(SettingsPage)),
        );
        await tester.tap(find.text(tr.text('sync')));
        await tester.pumpAndSettle();
      }, () => client);

      expect(requests, 1);
      final cacheRow = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(AccountAuthCache.key),
        ],
      ).getSingle();
      final cacheJson = jsonDecode(cacheRow.read<String>('value'))
          as Map<String, dynamic>;
      expect(cacheJson['directSyncEnabled'], isTrue);
      expect(cacheJson.containsKey('accountToken'), isFalse);
      expect(AccountAuthCache.load()?.accountToken, 'm03-entry-account-after');
      expect(AccountAuthCache.load()?.refreshToken, 'm03-entry-refresh-after');
    },
  );
}
