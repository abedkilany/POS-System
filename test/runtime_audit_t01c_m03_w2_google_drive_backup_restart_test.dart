import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-032 successful Drive backup survives local store reopen',
      () async {
    final directory = Directory.systemTemp.createTempSync(
      'm03-google-drive-restart-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    final secureStorageValues = <String, String>{};
    var fixture = await M03Fixture.open(
      file: databaseFile,
      secureStorageValues: secureStorageValues,
    );
    addTearDown(() => fixture.close());
    await GoogleDriveBackupService.saveSettings(
      GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'm03-drive-client',
        clientSecret: '',
        folderId: 'm03-drive-root',
        refreshToken: '',
        accessToken: 'm03-drive-access',
        accessTokenExpiresAt: DateTime.utc(2099),
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ),
    );

    var uploadedId = '';
    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files/m03-drive-root') {
        return http.Response(
          '{"id":"m03-drive-root","mimeType":"application/vnd.google-apps.folder","trashed":false}',
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files' &&
          request.url.queryParameters['q']?.contains("name = 'Backup now'") ==
              true) {
        return http.Response(
          '{"files":[{"id":"m03-manual-folder","name":"Backup now"}]}',
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files' &&
          request.url.queryParameters['q']
                  ?.contains("'m03-manual-folder' in parents") ==
              true) {
        return http.Response(
          '{"files":[{"id":"m03-persisted-drive-backup","name":"m03-backup.vtb","createdTime":"2026-01-01T00:00:00Z","size":"1"}]}',
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files') {
        return http.Response('{"files":[]}', 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/upload/drive/v3/files') {
        uploadedId = 'm03-persisted-drive-backup';
        return http.Response('{"id":"$uploadedId"}', 200);
      }
      return http.Response('unexpected request: ${request.method} ${request.url}',
          404);
    });

    await http.runWithClient(
      () => GoogleDriveBackupService.createBackupNow(
        fixture.store,
        reason: 'manual',
      ),
      () => client,
    );
    final firstSuccess = GoogleDriveBackupService.lastSuccessAt();
    expect(uploadedId, 'm03-persisted-drive-backup');
    expect(firstSuccess, isNotNull);

    await fixture.close();
    fixture = await M03Fixture.open(
      file: databaseFile,
      secureStorageValues: secureStorageValues,
    );
    final reopenedSettings = await GoogleDriveBackupService.loadSettings();
    expect(reopenedSettings.folderId, 'm03-drive-root');
    expect(reopenedSettings.accessToken, 'm03-drive-access');
    expect(GoogleDriveBackupService.lastSuccessAt(), firstSuccess);
    final files = await http.runWithClient(
      () => GoogleDriveBackupService.listBackupFiles(
        settings: reopenedSettings,
      ),
      () => client,
    );
    expect(files.map((file) => file.id), contains(uploadedId));
  });
}
