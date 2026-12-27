import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('automatic Google Drive success checkpoint survives store reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp(
      'm03-drive-auto-restart-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    final secureValues = <String, String>{};
    var fixture = await M03Fixture.open(
      file: databaseFile,
      secureStorageValues: secureValues,
    );
    addTearDown(fixture.close);
    final settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-w1-drive-restart-client',
      clientSecret: '',
      folderId: 'm03-w1-drive-restart-root',
      refreshToken: '',
      accessToken: 'm03-w1-drive-restart-token',
      accessTokenExpiresAt: DateTime.utc(2099, 1, 1),
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(settings);
    final uploads = <String>[];
    var createdFolder = 0;
    final client = MockClient((request) async {
      if (request.url.host != 'www.googleapis.com') {
        return http.Response('unexpected host', 404);
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files/m03-w1-drive-restart-root') {
        return http.Response(
          '{"id":"m03-w1-drive-restart-root","mimeType":"application/vnd.google-apps.folder","trashed":false}',
          200,
        );
      }
      if (request.method == 'GET' && request.url.path == '/drive/v3/files') {
        return http.Response('{"files":[]}', 200);
      }
      if (request.method == 'POST' && request.url.path == '/drive/v3/files') {
        createdFolder += 1;
        return http.Response(
          '{"id":"m03-w1-drive-restart-folder-$createdFolder"}',
          200,
        );
      }
      if (request.method == 'POST' &&
          request.url.path == '/upload/drive/v3/files') {
        uploads.add(request.url.path);
        return http.Response(
          '{"id":"m03-w1-drive-restart-upload-${uploads.length}"}',
          200,
        );
      }
      return http.Response('{"files":[]}', 200);
    });

    late String uploadedId;
    await http.runWithClient(() async {
      uploadedId = await GoogleDriveBackupService.createBackupNow(
        fixture.store,
        settings: settings,
        reason: 'auto',
      );
    }, () => client);
    final successBefore = GoogleDriveBackupService.lastSuccessAt();
    expect(uploadedId, 'm03-w1-drive-restart-upload-1');
    expect(uploads, hasLength(3));
    expect(successBefore, isNotNull);

    await fixture.close();
    fixture = await M03Fixture.open(
      file: databaseFile,
      secureStorageValues: secureValues,
    );
    addTearDown(fixture.close);
    final reopenedSettings = await GoogleDriveBackupService.loadSettings();

    expect(reopenedSettings.enabled, isTrue);
    expect(reopenedSettings.folderId, settings.folderId);
    expect(reopenedSettings.accessToken, settings.accessToken);
    expect(GoogleDriveBackupService.lastSuccessAt(), successBefore);
    expect(
      LocalDatabaseService.getString('google_drive_backup_last_success_v1'),
      successBefore?.toIso8601String(),
    );
    expect(uploads, hasLength(3));
  });
}
