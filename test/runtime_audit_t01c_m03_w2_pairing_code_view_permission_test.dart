import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'AUX-077.permissions sync-view actor can reveal the Direct pairing code',
    (tester) async {
      m03UseWideView(tester);
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(role: DeviceRole.host),
      ))!;
      addTearDown(fixture.close);
      await tester.runAsync(() => fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w2-pairing-status-viewer',
          fullName: 'M03 pairing status viewer',
          username: 'm03-w2-pairing-status-viewer',
          passwordHash: '',
          roleId: 'm03-w2-pairing-status-viewer',
        ),
        currentRole: 'M03 pairing status viewer',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
        },
        rememberLogin: false,
      ));
      await LocalDatabaseService.setString(
        'direct_pairing_code_v1',
        'M03-RESTRICTED-CODE',
      );
      await LocalDatabaseService.setString(
        'direct_pairing_expires_at_v1',
        DateTime.now().add(const Duration(minutes: 2)).toIso8601String(),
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
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();

      expect(fixture.store.security.hasPermission(AppPermission.syncView), isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.syncManage), isFalse);
      final showCode = find.widgetWithText(TextButton, tr.text('show_code'));
      expect(showCode, findsOneWidget);
      expect(tester.widget<TextButton>(showCode).onPressed, isNotNull);
      await tester.tap(showCode);
      await tester.pumpAndSettle();

      expect(find.text('M03-RESTRICTED-CODE'), findsOneWidget);
      expect(
        LocalDatabaseService.getString('direct_pairing_code_v1'),
        'M03-RESTRICTED-CODE',
      );
    },
  );
}
