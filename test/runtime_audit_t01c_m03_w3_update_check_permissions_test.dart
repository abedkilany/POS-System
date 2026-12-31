import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 settings viewer without settings.manage can reach check for updates',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      addTearDown(() {
        AppUpdateService.status.value = const AppUpdateUiState();
      });
      AppUpdateService.status.value = const AppUpdateUiState();

      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-update-check-viewer',
          fullName: 'M03 Update Check Viewer',
          username: 'm03-update-check-viewer',
          passwordHash: '',
          roleId: 'm03-update-check-viewer',
        ),
        currentRole: 'M03 Update Check Viewer',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      );
      expect(
        fixture.store.security.hasPermission(AppPermission.settingsManage),
        isFalse,
      );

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
        tr.text('check_for_updates'),
      );
      expect(action, findsOneWidget);
      expect(tester.widget<FilledButton>(action).onPressed, isNotNull);
      expect(AppUpdateService.status.value.latest, isNull);
    },
  );
}
