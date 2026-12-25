import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    'M03 saved Drive folder link remains copyable after fixture reopen',
    (tester) async {
      m03UseWideView(tester);
      final root = Directory.systemTemp.createTempSync('m03-drive-link-restart-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}/store.sqlite');
      final secureValues = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      const folderId = 'm03-drive-folder-after-restart';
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

      final copiedLinks = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final arguments = call.arguments as Map<Object?, Object?>;
          copiedLinks.add(arguments['text'] as String);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ));

      var tr = await _openDriveSettings(tester, fixture);
      final linkButton = find.widgetWithText(
        OutlinedButton,
        tr.text('copy_drive_folder_link'),
      );
      expect(linkButton, findsOneWidget);
      await tester.tap(linkButton);
      await tester.pumpAndSettle();
      expect(copiedLinks, ['https://drive.google.com/drive/folders/$folderId']);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await fixture.close();
      final reopened = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      tr = await _openDriveSettings(tester, reopened);
      final reopenedButton = find.widgetWithText(
        OutlinedButton,
        tr.text('copy_drive_folder_link'),
      );
      expect(reopenedButton, findsOneWidget);
      await tester.tap(reopenedButton);
      await tester.pumpAndSettle();

      expect(
        copiedLinks,
        [
          'https://drive.google.com/drive/folders/$folderId',
          'https://drive.google.com/drive/folders/$folderId',
        ],
      );
      expect((await GoogleDriveBackupService.loadSettings()).folderId, folderId);
    },
  );
}
