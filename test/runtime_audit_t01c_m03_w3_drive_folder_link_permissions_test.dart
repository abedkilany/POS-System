import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 backup-export actor can copy the saved Drive folder link',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const folderId = 'm03-export-only-drive-folder';
      const settings = GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'm03-drive-client',
        clientSecret: 'm03-drive-secret',
        folderId: folderId,
        refreshToken: 'M03-refresh-token',
        accessToken: 'M03-access-token',
        accessTokenExpiresAt: null,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 6,
      );
      await GoogleDriveBackupService.saveSettings(settings);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w3-drive-export-only',
          fullName: 'M03 Drive export actor',
          username: 'm03-w3-drive-export-only',
          passwordHash: '',
          roleId: 'm03-w3-drive-export-only',
        ),
        currentRole: 'm03-w3-drive-export-only',
        permissions: const <String>{AppPermission.backupExport},
        rememberLogin: false,
      );
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final arguments = call.arguments as Map<Object?, Object?>;
          copied = arguments['text'] as String;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ));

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

      final copyLink = find.widgetWithText(
        OutlinedButton,
        tr.text('copy_drive_folder_link'),
      );
      expect(copyLink, findsOneWidget);
      expect(fixture.store.security.hasPermission(AppPermission.backupExport),
          isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.backupManage),
          isFalse);
      await tester.tap(copyLink);
      await tester.pumpAndSettle();

      expect(copied, 'https://drive.google.com/drive/folders/$folderId');
      expect((await GoogleDriveBackupService.loadSettings()).folderId, folderId);
    },
  );
}
