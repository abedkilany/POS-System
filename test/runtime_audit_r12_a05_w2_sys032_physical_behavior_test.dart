import 'dart:convert';
import 'dart:typed_data';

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

Future<void> _grantBackupExport(M03Fixture fixture) =>
    fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'r12-sys032-actor',
        fullName: 'R12 SYS-032 actor',
        username: 'r12-sys032-actor',
        passwordHash: '',
        roleId: 'r12-sys032-role',
      ),
      currentRole: 'r12-sys032-role',
      permissions: {
        AppPermission.backupExport,
        AppPermission.backupManage,
      },
      rememberLogin: false,
    );

int _indexOfBytes(List<int> bytes, List<int> sequence) {
  for (var index = 0; index <= bytes.length - sequence.length; index += 1) {
    var matches = true;
    for (var offset = 0; offset < sequence.length; offset += 1) {
      if (bytes[index + offset] != sequence[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return index;
  }
  return -1;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Drive Backup now uploads the encrypted archive through the settings route',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final uploads = <http.Request>[];
      final remoteFiles = <Map<String, Object?>>[];
      final fixtureHolder = <M03Fixture>[];
      await http.runWithClient(
        () async {
          final fixture = (await tester.runAsync(M03Fixture.open))!;
          fixtureHolder.add(fixture);
          await _grantBackupExport(fixture);
          await GoogleDriveBackupService.saveSettings(
            GoogleDriveBackupSettings(
              enabled: true,
              clientId: 'r12-sys032-client',
              clientSecret: '',
              folderId: 'r12-sys032-root-folder',
              refreshToken: 'r12-sys032-refresh',
              accessToken: 'r12-sys032-access',
              accessTokenExpiresAt:
                  DateTime.now().add(const Duration(hours: 1)),
              dailyCount: 7,
              weeklyCount: 4,
              monthlyCount: 3,
            ),
          );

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
          final backupNow = find.widgetWithText(
            FilledButton,
            tr.text('backup_now'),
          );
          await tester.ensureVisible(backupNow);
          await tester.tap(backupNow);
          await tester.pumpAndSettle();

          expect(uploads, hasLength(1));
          expect(uploads.single.method, 'POST');
          expect(uploads.single.url.host, 'www.googleapis.com');
          expect(uploads.single.url.path, '/upload/drive/v3/files');
          expect(
            uploads.single.headers.entries
                .singleWhere((entry) =>
                    entry.key.toLowerCase() == 'authorization')
                .value,
            'Bearer r12-sys032-access',
          );
          expect(
            uploads.single.headers['content-type'],
            startsWith('multipart/related; boundary=ventio_'),
          );
          final body = uploads.single.bodyBytes;
          final bodyText = String.fromCharCodes(body);
          expect(bodyText, contains('ventio_manual_'));
          expect(bodyText, contains('r12-sys032-backup-now-folder'));
          expect(_indexOfBytes(body, <int>[0x50, 0x4b, 0x03, 0x04]),
              greaterThanOrEqualTo(0));
          expect(GoogleDriveBackupService.lastSuccessAt(), isNotNull);
          final listed = await GoogleDriveBackupService.listBackupFiles();
          expect(listed, hasLength(1));
          expect(listed.single.id, 'r12-sys032-uploaded-backup');
          expect(listed.single.name, contains('ventio_manual_'));
          tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
          expect(find.text(tr.text('google_drive_backup_completed')), findsOneWidget);
        },
        () => MockClient((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/drive/v3/files/r12-sys032-root-folder') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'id': 'r12-sys032-root-folder',
                'mimeType': 'application/vnd.google-apps.folder',
                'trashed': false,
              }),
              200,
            );
          }
          if (request.method == 'GET' &&
              request.url.path == '/drive/v3/files') {
            final query = request.url.queryParameters['q'] ?? '';
            if (query.contains("name = 'Backup now'")) {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'files': <Map<String, String>>[
                    {
                      'id': 'r12-sys032-backup-now-folder',
                      'name': 'Backup now',
                    },
                  ],
                }),
                200,
              );
            }
            if (query.contains("name contains '.vtb'")) {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'files': remoteFiles,
                }),
                200,
              );
            }
            return http.Response(
              '{"files":[]}',
              200,
            );
          }
          if (request.method == 'POST' &&
              request.url.path == '/upload/drive/v3/files') {
            final upload = request as http.Request;
            uploads.add(upload);
            final contentType = upload.headers.entries
                .firstWhere((entry) =>
                    entry.key.toLowerCase() == 'content-type')
                .value;
            final boundary = contentType.split('boundary=').last;
            final bodyText = String.fromCharCodes(upload.bodyBytes);
            final metadataStart = bodyText.indexOf('\r\n\r\n') + 4;
            final metadataEnd =
                bodyText.indexOf('\r\n--$boundary', metadataStart);
            final metadata = jsonDecode(
                bodyText.substring(metadataStart, metadataEnd).trim()) as Map;
            remoteFiles.add(<String, Object?>{
              'id': 'r12-sys032-uploaded-backup',
              'name': metadata['name'],
              'parents': metadata['parents'],
              'createdTime': DateTime.now().toUtc().toIso8601String(),
              'size': upload.bodyBytes.length,
            });
            return http.Response('{"id":"r12-sys032-uploaded-backup"}', 200);
          }
          return http.Response(
            '{"error":"unexpected isolated mock request"}',
            500,
          );
        }),
      );
      expect(fixtureHolder, hasLength(1));
    },
  );
}
