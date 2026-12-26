import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M03 settings viewer without settings.manage can reach the updater action',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      addTearDown(() {
        AppUpdateService.status.value = const AppUpdateUiState();
      });

      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-update-settings-viewer',
          fullName: 'M03 Update Settings Viewer',
          username: 'm03-update-settings-viewer',
          passwordHash: '',
          roleId: 'm03-update-settings-viewer',
        ),
        currentRole: 'M03 Update Settings Viewer',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      );
      expect(
        fixture.store.security.hasPermission(AppPermission.settingsManage),
        isFalse,
      );

      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9902,
        windowsUrl: 'https://updates.invalid/m03-viewer-setup.exe',
        sizeBytes: 8,
      );
      AppUpdateService.status.value = AppUpdateUiState(latest: update);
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

      final action = find.widgetWithText(
        FilledButton,
        tr.text('install_update'),
      );
      expect(action, findsOneWidget);
      expect(tester.widget<FilledButton>(action).onPressed, isNotNull);
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
    },
    skip: !Platform.isWindows,
  );
}
