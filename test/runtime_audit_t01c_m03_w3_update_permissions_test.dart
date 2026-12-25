import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 settings-view actor can access the update-check action',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-update-settings-viewer',
          fullName: 'M03 update settings viewer',
          username: 'm03-update-settings-viewer',
          passwordHash: '',
          roleId: 'm03-update-settings-viewer',
        ),
        currentRole: 'm03-update-settings-viewer',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      );

      await tester.pumpWidget(
        m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      expect(fixture.store.security.hasPermission(AppPermission.settingsView),
          isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.settingsManage),
          isFalse);
      await tester.tap(find.text(tr.text('about_ventio')));
      await tester.pumpAndSettle();

      final checkAction = find.widgetWithText(
        FilledButton,
        tr.text('check_for_updates'),
      );
      expect(checkAction, findsOneWidget);
      expect(tester.widget<FilledButton>(checkAction).onPressed, isNotNull);
    },
  );
}
