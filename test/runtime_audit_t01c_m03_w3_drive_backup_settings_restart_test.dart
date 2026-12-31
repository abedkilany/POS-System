import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<AppLocalizations> _openDriveSettings(
  WidgetTester tester,
  M03Fixture fixture,
) async {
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
  return tr;
}

void main() {
  testWidgets(
    'M03 Drive backup settings saved through Settings survive SQLite reopen',
    (tester) async {
      m03UseWideView(tester);
      final root = Directory.systemTemp.createTempSync('m03-drive-settings-restart-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}/store.sqlite');
      final secureValues = <String, String>{};
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      await GoogleDriveBackupService.saveSettings(
        const GoogleDriveBackupSettings(
          enabled: false,
          clientId: 'm03-drive-client-before',
          clientSecret: 'm03-drive-secret-before',
          folderId: 'm03-drive-folder-before',
          refreshToken: 'M03-refresh-token',
          accessToken: 'M03-access-token',
          accessTokenExpiresAt: null,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 6,
        ),
      );

      var tr = await _openDriveSettings(tester, fixture);
      final folderField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText ==
                tr.text('drive_folder_id_optional'),
      );
      expect(folderField, findsOneWidget);
      await tester.enterText(folderField, 'm03-drive-folder-saved-by-settings');
      final save =
          find.widgetWithText(OutlinedButton, tr.text('save_backup_settings'));
      expect(save, findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        (await GoogleDriveBackupService.loadSettings()).folderId,
        'm03-drive-folder-saved-by-settings',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await fixture.close();
      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      tr = await _openDriveSettings(tester, fixture);

      final reopenedField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText ==
                tr.text('drive_folder_id_optional'),
      );
      expect(reopenedField, findsOneWidget);
      expect(
        tester.widget<TextField>(reopenedField).controller!.text,
        'm03-drive-folder-saved-by-settings',
      );
      final reopenedSettings = await GoogleDriveBackupService.loadSettings();
      expect(reopenedSettings.folderId, 'm03-drive-folder-saved-by-settings');
      expect(reopenedSettings.clientId, 'm03-drive-client-before');
      expect(reopenedSettings.clientSecret, 'm03-drive-secret-before');
      expect(reopenedSettings.refreshToken, 'M03-refresh-token');
      expect(reopenedSettings.accessToken, 'M03-access-token');
    },
  );

  testWidgets(
    'M03 Drive settings folder-write failure leaves the earlier client ID durable',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await GoogleDriveBackupService.saveSettings(
        const GoogleDriveBackupSettings(
          enabled: false,
          clientId: 'm03-drive-client-before-failure',
          clientSecret: 'M03-secret-before-failure',
          folderId: 'm03-folder-before-failure',
          refreshToken: 'M03-refresh-before-failure',
          accessToken: 'M03-access-before-failure',
          accessTokenExpiresAt: null,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 6,
        ),
      );
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_fail_drive_folder_setting
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = 'google_drive_backup_folder_id_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected Drive folder setting failure');
        END;
      ''');

      final tr = await _openDriveSettings(tester, fixture);
      final clientField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText ==
                tr.text('google_oauth_client_id'),
      );
      final folderField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText ==
                tr.text('drive_folder_id_optional'),
      );
      await tester.enterText(clientField, 'm03-drive-client-after-failure');
      await tester.enterText(folderField, 'm03-folder-after-failure');
      await tester.tap(
        find.widgetWithText(OutlinedButton, tr.text('save_backup_settings')),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('M03 injected Drive folder setting failure'),
        findsOneWidget,
      );
      final clientRow = await fixture.database.customSelect(
        'SELECT value FROM local_key_values '
        'WHERE key = \'google_drive_backup_client_id_v1\'',
      ).getSingle();
      final folderRow = await fixture.database.customSelect(
        'SELECT value FROM local_key_values '
        'WHERE key = \'google_drive_backup_folder_id_v1\'',
      ).getSingle();
      expect(clientRow.read<String>('value'), 'm03-drive-client-after-failure');
      expect(folderRow.read<String>('value'), 'm03-folder-before-failure');
      final loaded = await GoogleDriveBackupService.loadSettings();
      expect(loaded.clientId, 'm03-drive-client-after-failure');
      expect(loaded.folderId, 'm03-folder-before-failure');
    },
  );

  testWidgets(
    'M03 enabled automatic Drive backup survives SQLite reopen',
    (tester) async {
      m03UseWideView(tester);
      final root =
          Directory.systemTemp.createTempSync('m03-drive-enabled-restart-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}/store.sqlite');
      final secureValues = <String, String>{};
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      await GoogleDriveBackupService.saveSettings(
        const GoogleDriveBackupSettings(
          enabled: false,
          clientId: 'm03-drive-enabled-client',
          clientSecret: 'm03-drive-enabled-secret',
          folderId: 'm03-drive-enabled-folder',
          refreshToken: 'M03-enabled-refresh-token',
          accessToken: 'M03-enabled-access-token',
          accessTokenExpiresAt: null,
          dailyCount: 3,
          weeklyCount: 2,
          monthlyCount: 1,
        ),
      );

      var tr = await _openDriveSettings(tester, fixture);
      final googleDriveTitle = find.text(tr.text('google_drive_backup'));
      final driveTile = find.ancestor(
        of: googleDriveTitle,
        matching: find.byType(InkWell),
      );
      final driveSwitch =
          find.descendant(of: driveTile, matching: find.byType(Switch));
      expect(driveSwitch, findsOneWidget);
      expect(tester.widget<Switch>(driveSwitch).value, isFalse);
      await tester.tap(driveSwitch);
      await tester.pumpAndSettle();
      expect((await GoogleDriveBackupService.loadSettings()).enabled, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await fixture.close();
      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      tr = await _openDriveSettings(tester, fixture);

      final reopenedTitle = find.text(tr.text('google_drive_backup'));
      final reopenedTile = find.ancestor(
        of: reopenedTitle,
        matching: find.byType(InkWell),
      );
      final reopenedSwitch =
          find.descendant(of: reopenedTile, matching: find.byType(Switch));
      expect(reopenedSwitch, findsOneWidget);
      expect(tester.widget<Switch>(reopenedSwitch).value, isTrue);
      final reopenedSettings = await GoogleDriveBackupService.loadSettings();
      expect(reopenedSettings.enabled, isTrue);
      expect(reopenedSettings.clientId, 'm03-drive-enabled-client');
      expect(reopenedSettings.folderId, 'm03-drive-enabled-folder');
    },
  );
}
