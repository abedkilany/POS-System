import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R12-A06-W1 AUX-032 rejects an incomplete Windows release manifest in Settings',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);

      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, Object?>{
            'version': '99.1.0',
            'build': 9910,
          }),
          HttpStatus.ok,
        );
      });
      addTearDown(client.close);
      final service = AppUpdateService(client: client);
      setAppUpdateServiceForTesting(service);
      AppUpdateService.status.value = const AppUpdateUiState();
      addTearDown(() {
        setAppUpdateServiceForTesting(null);
        AppUpdateService.status.value = const AppUpdateUiState();
      });

      await tester.pumpWidget(
        m03App(
          SettingsPage(
            store: fixture.store,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('about_ventio')).first);
      await tester.pumpAndSettle();
      final checkButton = find.widgetWithText(
        FilledButton,
        tr.text('check_for_updates'),
      );
      expect(checkButton, findsOneWidget);
      await tester.tap(checkButton);
      await tester.pumpAndSettle();

      expect(service.isSupported, isTrue);
      expect(requests, hasLength(1));
      expect(requests.single.method, 'GET');
      expect(requests.single.url.path, '/releases/latest.json');
      expect(AppUpdateService.status.value.latest, isNull);
      expect(find.text(tr.text('could_not_check_updates')), findsOneWidget);
      expect(find.text(tr.text('you_are_up_to_date')), findsNothing);
      expect(
        find.ancestor(
          of: find.text(tr.text('install_update')),
          matching: find.byWidgetPredicate((widget) => widget is FilledButton),
        ),
        findsNothing,
      );
      final savedRecords = await fixture.database.customSelect(
        "SELECT key FROM local_key_values WHERE key = 'ventio_update_download_record_v1'",
      ).get();
      expect(savedRecords, isEmpty);
    },
    skip: !Platform.isWindows,
  );
  testWidgets('AUX-032.permissions update controls denied without settingsManage', (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(id: 'r13-viewer', fullName: 'Viewer',
          username: 'viewer', passwordHash: '', roleId: 'r13-viewer'),
      currentRole: 'r13-viewer',
      permissions: <String>{AppPermission.settingsView},
      rememberLogin: false,
    );
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response('{}', 200);
    });
    addTearDown(client.close);
    setAppUpdateServiceForTesting(AppUpdateService(client: client));
    addTearDown(() {
      setAppUpdateServiceForTesting(null);
      AppUpdateService.status.value = const AppUpdateUiState();
    });
    await tester.pumpWidget(m03App(SettingsPage(
      store: fixture.store, onLocaleChanged: (_) {}, onThemeModeChanged: (_) {},
      themeMode: ThemeMode.light,
    )));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('about_ventio')).first);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, tr.text('check_for_updates')), findsNothing);
    expect(find.text(tr.text('install_update')), findsNothing);
    expect(requests, 0);
  }, skip: !Platform.isWindows);

}
