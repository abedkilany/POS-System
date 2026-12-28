import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _grantBackupManage(M03Fixture fixture) =>
    fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'r12-sys031-actor',
        fullName: 'R12 SYS-031 actor',
        username: 'r12-sys031-actor',
        passwordHash: '',
        roleId: 'r12-sys031-role',
      ),
      currentRole: 'r12-sys031-role',
      permissions: {
        AppPermission.backupManage,
        AppPermission.backupExport,
      },
      rememberLogin: false,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Drive disconnect failure preserves credentials and restores the UI state',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixture = (await tester.runAsync(M03Fixture.open))!;
      final expiresAt = DateTime.utc(2026, 5, 1, 12);
      final before = GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'r12-sys031-client',
        clientSecret: 'r12-sys031-secret',
        folderId: 'r12-sys031-folder',
        refreshToken: 'r12-sys031-refresh',
        accessToken: 'r12-sys031-access',
        accessTokenExpiresAt: expiresAt,
        dailyCount: 9,
        weeklyCount: 5,
        monthlyCount: 2,
      );
      await _grantBackupManage(fixture);
      await GoogleDriveBackupService.saveSettings(before);

      const triggerName = 'r12_sys031_late_monthly_write_failure';
      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER $triggerName BEFORE INSERT ON settings
        WHEN NEW.key = 'google_drive_backup_monthly_count_v1'
        BEGIN SELECT RAISE(ABORT, 'r12 sys031 monthly write fault'); END
      ''');
      try {
        await tester.pumpWidget(m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )));
        await tester.pumpAndSettle();
        var tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        await tester.tap(find.text(tr.text('settings_backups')));
        await tester.pumpAndSettle();
        tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        final header = find.text(tr.text('google_drive_backup'));
        await tester.ensureVisible(header);
        await tester.tap(header);
        await tester.pumpAndSettle();

        final disconnect = find.widgetWithText(
          TextButton,
          tr.text('disconnect'),
        );
        expect(disconnect, findsOneWidget);
        await tester.ensureVisible(disconnect);
        await tester.tap(disconnect);
        await tester.pumpAndSettle();

        final saved = await GoogleDriveBackupService.loadSettings();
        expect(
          (
            saved.enabled,
            saved.clientId,
            saved.clientSecret,
            saved.folderId,
            saved.refreshToken,
            saved.accessToken,
            saved.accessTokenExpiresAt,
            saved.dailyCount,
            saved.weeklyCount,
            saved.monthlyCount,
          ),
          (
            before.enabled,
            before.clientId,
            before.clientSecret,
            before.folderId,
            before.refreshToken,
            before.accessToken,
            before.accessTokenExpiresAt,
            before.dailyCount,
            before.weeklyCount,
            before.monthlyCount,
          ),
        );
        tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        final failurePrefix =
            tr.text('could_not_save_google_drive_settings').split('{').first;
        expect(find.textContaining(failurePrefix), findsOneWidget);
        final restoredDisconnect = find.widgetWithText(
          TextButton,
          tr.text('disconnect'),
        );
        expect(restoredDisconnect, findsOneWidget);
        expect(
          tester.widget<TextButton>(restoredDisconnect).onPressed,
          isNotNull,
        );
      } finally {
        await fixture.database.customStatement('DROP TRIGGER $triggerName');
      }
    },
  );
}
