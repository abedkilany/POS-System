import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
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
      setAppUpdateServiceForTesting(AppUpdateService(client: client));
      addTearDown(() => setAppUpdateServiceForTesting(null));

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
        expect(find.textContaining('99.0.0'), findsWidgets);
        expect(find.textContaining(tr.text('update_available')), findsOneWidget);
        expect(
          find.ancestor(of: find.text(tr.text('install_update')), matching: find.byWidgetPredicate((w) => w is FilledButton)),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )));
        await tester.pumpAndSettle();
        await tester.tap(find.text(tr.text('about_ventio')).first);
        await tester.pumpAndSettle();
        final checkAgain = find.widgetWithText(
          FilledButton,
          tr.text('check_for_updates'),
        );
        expect(checkAgain, findsOneWidget);
        await tester.tap(checkAgain);
        await tester.pumpAndSettle();
        expect(manifestReads, 2);
        expect(find.text(tr.text('you_are_up_to_date')), findsOneWidget);
        expect(find.textContaining('99.0.0'), findsNothing);
        expect(find.ancestor(of: find.text(tr.text('install_update')), matching: find.byWidgetPredicate((w) => w is FilledButton)), findsNothing);
        expect(await AppUpdateService().getDownloadedInstallerPath(
          const AppUpdateInfo(version: '99.0.0', build: 9912)), isNull);
        expect(
          find.ancestor(of: find.text(tr.text('check_for_updates')), matching: find.byWidgetPredicate((w) => w is FilledButton)),
          findsOneWidget,
        );
      }, () => client);
    },
    skip: !Platform.isWindows,
  );
}
