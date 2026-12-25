import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'sync-view actor cannot persist LAN settings without sync-manage permission',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w1-sync-view-only',
          fullName: 'M03 sync view only',
          username: 'm03-sync-view-only',
          passwordHash: '',
          roleId: 'm03-w1-sync-view-only',
        ),
        currentRole: 'm03-w1-sync-view-only',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
        },
        rememberLogin: false,
      );
      final identityBefore = fixture.store.runtime.identity.toJson();
      final lanBefore = LanSyncSettings.load().toJson();
      m03UseWideView(tester);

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
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();

      final lanTile = find.ancestor(
        of: find.text(tr.text('lan_sync')),
        matching: find.byType(ExpansionTile),
      );
      final lanSwitch = find.descendant(
        of: lanTile,
        matching: find.byType(Switch),
      );
      expect(lanSwitch, findsOneWidget);
      await tester.tap(lanSwitch);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('You do not have permission: sync.manage'),
        findsOneWidget,
      );
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(LanSyncSettings.load().toJson(), lanBefore);
    },
  );
}
