import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Google Drive download writes the selected remote backup bytes to the chosen file',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final expiry = DateTime.utc(2099, 2, 3, 4, 5, 6);
      final expectedBytes = <int>[0x56, 0x54, 0x42, 0x2d, 0x4d, 0x30, 0x33];
      await GoogleDriveBackupService.saveSettings(
        GoogleDriveBackupSettings(
          enabled: true,
          clientId: 'm03-google-client',
          clientSecret: '',
          folderId: 'm03-root-folder',
          refreshToken: '',
          accessToken: 'm03-google-access-token',
          accessTokenExpiresAt: expiry,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 3,
        ),
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w1-drive-download-manager',
          fullName: 'M03 Drive download manager',
          username: 'm03-drive-download-manager',
          passwordHash: '',
          roleId: 'm03-w1-drive-download-manager',
        ),
        currentRole: 'm03-w1-drive-download-manager',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.backupManage,
        },
        rememberLogin: false,
      );

      final directory = Directory.systemTemp.createTempSync('m03-drive-download-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final output = File('${directory.path}/m03-selected-backup.vtb');
      final picker = M03SavePicker(output.path);
      m03UsePicker(picker);
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.url.host != 'www.googleapis.com') {
          return http.Response('unexpected host', 404);
        }
        if (request.url.path == '/drive/v3/files' &&
            request.url.queryParameters['q']?.contains("name = 'Backup now'") ==
                true) {
          return http.Response(
            '{"files":[{"id":"m03-backup-folder","name":"Backup now"}]}',
            200,
          );
        }
        if (request.url.path == '/drive/v3/files' &&
            request.url.queryParameters['q']?.contains("'m03-backup-folder' in parents") ==
                true) {
          return http.Response(
            '{"files":[{"id":"m03-backup-file","name":"m03-cloud-backup.vtb","createdTime":"2026-01-01T00:00:00Z","size":"7"}]}',
            200,
          );
        }
        if (request.url.path == '/drive/v3/files/m03-backup-file' &&
            request.url.queryParameters['alt'] == 'media') {
          return http.Response.bytes(expectedBytes, 200);
        }
        return http.Response('{"files":[]}', 200);
      });

      m03UseWideView(tester);
      await http.runWithClient(() async {
        await tester.pumpWidget(m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )));
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        await tester.tap(find.text(tr.text('settings_backups')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(InkWell, tr.text('google_drive_backup')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(OutlinedButton, tr.text('download_from_drive')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('m03-cloud-backup.vtb'));
        await tester.pumpAndSettle();

        expect(picker.requests, <String>['m03-cloud-backup.vtb']);
        expect(await output.readAsBytes(), expectedBytes);
        expect(
          requests.any((request) =>
              request.url.path == '/drive/v3/files/m03-backup-file' &&
              request.url.queryParameters['alt'] == 'media'),
          isTrue,
        );
      }, () => client);

      await tester.pumpWidget(m03App(const SizedBox.shrink()));
      await tester.pumpAndSettle();
      await fixture.close();
      final reopened = await M03Fixture.open();
      addTearDown(reopened.close);
      expect(await output.readAsBytes(), expectedBytes);
    },
  );
}
