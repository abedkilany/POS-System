import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 connected Drive settings omit folder-link copy when folder ID is blank',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const seeded = GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'm03-drive-client',
        clientSecret: 'm03-drive-secret',
        folderId: '',
        refreshToken: 'M03-refresh-token',
        accessToken: 'M03-access-token',
        accessTokenExpiresAt: null,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 6,
      );
      await GoogleDriveBackupService.saveSettings(seeded);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-drive-settings-manager',
          fullName: 'M03 backup manager',
          username: 'm03-drive-settings-manager',
          passwordHash: '',
          roleId: 'm03-drive-settings-manager',
        ),
        currentRole: 'm03-drive-settings-manager',
        permissions: const <String>{AppPermission.backupManage},
        rememberLogin: false,
      );

      await tester.pumpWidget(
        m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_backups')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('google_drive_backup')));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('google_drive_is_connected')), findsOneWidget);
      expect(find.text(tr.text('copy_drive_folder_link')), findsNothing);
      final after = await GoogleDriveBackupService.loadSettings();
      expect(after.isAuthorized, isTrue);
      expect(after.folderId, isEmpty);
    },
  );
}
