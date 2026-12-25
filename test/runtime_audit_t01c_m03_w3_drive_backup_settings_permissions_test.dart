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
    'M03 actor without backup grants cannot open automatic Drive backup settings',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const seeded = GoogleDriveBackupSettings(
        enabled: false,
        clientId: 'm03-drive-client',
        clientSecret: 'm03-drive-secret',
        folderId: 'm03-drive-folder',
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
          id: 'm03-backup-settings-restricted',
          fullName: 'M03 backup restricted actor',
          username: 'm03-backup-settings-restricted',
          passwordHash: '',
          roleId: 'm03-backup-settings-restricted',
        ),
        currentRole: 'm03-backup-settings-restricted',
        permissions: const <String>{},
        rememberLogin: false,
      );
      final before = await GoogleDriveBackupService.loadSettings();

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

      expect(fixture.store.security.hasPermission(AppPermission.backupExport), isFalse);
      expect(fixture.store.security.hasPermission(AppPermission.backupRestore), isFalse);
      expect(fixture.store.security.hasPermission(AppPermission.backupManage), isFalse);
      expect(find.text(tr.text('settings_backups')), findsNothing);
      expect(find.text(tr.text('google_drive_backup')), findsNothing);
      expect(find.text(tr.text('copy_drive_folder_link')), findsNothing);
      expect(find.widgetWithText(OutlinedButton, tr.text('save_backup_settings')),
          findsNothing);

      final after = await GoogleDriveBackupService.loadSettings();
      expect(after.enabled, before.enabled);
      expect(after.clientId, before.clientId);
      expect(after.clientSecret, before.clientSecret);
      expect(after.folderId, before.folderId);
      expect(after.isAuthorized, isTrue);
      expect(after.refreshToken, before.refreshToken);
      expect(after.accessToken, before.accessToken);
      expect(after.accessTokenExpiresAt, before.accessTokenExpiresAt);
      expect(after.dailyCount, before.dailyCount);
      expect(after.weeklyCount, before.weeklyCount);
      expect(after.monthlyCount, before.monthlyCount);
    },
  );
}
