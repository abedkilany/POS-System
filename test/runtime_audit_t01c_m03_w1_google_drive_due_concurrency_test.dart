import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('automatic Google Drive due check does not overlap an active upload',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-w1-drive-concurrency-client',
      clientSecret: '',
      folderId: 'm03-w1-drive-concurrency-root',
      refreshToken: '',
      accessToken: 'm03-w1-drive-concurrency-token',
      accessTokenExpiresAt: DateTime.utc(2099, 1, 1),
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(settings);
    final uploadEntered = Completer<void>();
    final releaseUpload = Completer<http.Response>();
    final requests = <String>[];
    final client = MockClient((request) async {
      requests.add(request.url.path);
      if (request.url.host != 'www.googleapis.com') {
        return http.Response('unexpected host', 404);
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files/m03-w1-drive-concurrency-root') {
        return http.Response(
          '{"id":"m03-w1-drive-concurrency-root","mimeType":"application/vnd.google-apps.folder","trashed":false}',
          200,
        );
      }
      if (request.method == 'GET' && request.url.path == '/drive/v3/files') {
        return http.Response('{"files":[]}', 200);
      }
      if (request.method == 'POST' && request.url.path == '/drive/v3/files') {
        return http.Response('{"id":"m03-w1-drive-concurrency-folder"}', 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/upload/drive/v3/files') {
        if (!uploadEntered.isCompleted) uploadEntered.complete();
        return releaseUpload.future;
      }
      return http.Response('{"files":[]}', 200);
    });

    final activeBackup = http.runWithClient(
      () => GoogleDriveBackupService.createBackupNow(
        fixture.store,
        settings: settings,
      ),
      () => client,
    );
    try {
      await uploadEntered.future;
      final requestCountBeforeDueCheck = requests.length;
      await GoogleDriveBackupService.runDueBackup(fixture.store);
      expect(requests, hasLength(requestCountBeforeDueCheck));
      expect(
        requests.where((path) => path == '/upload/drive/v3/files'),
        hasLength(1),
      );
    } finally {
      if (!releaseUpload.isCompleted) {
        releaseUpload.complete(http.Response('{"id":"m03-w1-drive-upload"}', 200));
      }
    }

    expect(await activeBackup, 'm03-w1-drive-upload');
    expect(
      LocalDatabaseService.getString('google_drive_backup_last_success_v1'),
      isNotNull,
    );
  });
}
