import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 settings actor without sync view cannot enter entitlement refresh route',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-no-sync-view-entitlement-actor',
          fullName: 'M03 no sync view actor',
          username: 'm03-no-sync-view-entitlement-actor',
          passwordHash: '',
          roleId: 'm03-no-sync-view-entitlement-actor',
        ),
        currentRole: 'm03-no-sync-view-entitlement-actor',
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

      expect(fixture.store.security.hasPermission(AppPermission.syncView),
          isFalse);
      expect(fixture.store.security.hasPermission(AppPermission.syncManage),
          isFalse);
      expect(find.text(tr.text('sync')), findsNothing);
      expect(find.byType(SettingsPage), findsOneWidget);
    },
  );
}
