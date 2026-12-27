import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('rejected Google Drive upload preserves the previous success checkpoint',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-w1-drive-failure-client',
      clientSecret: '',
      folderId: 'm03-w1-drive-failure-root',
      refreshToken: '',
      accessToken: 'm03-w1-drive-failure-token',
      accessTokenExpiresAt: DateTime.utc(2099, 1, 1),
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(settings);
    const previousSuccess = '2025-01-02T03:04:05.000Z';
    await LocalDatabaseService.setString(
      'google_drive_backup_last_success_v1',
      previousSuccess,
    );
    final requests = <String>[];
    final client = MockClient((request) async {
      requests.add(request.url.path);
      if (request.url.host != 'www.googleapis.com') {
        return http.Response('unexpected host', 404);
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files/m03-w1-drive-failure-root') {
        return http.Response(
          '{"id":"m03-w1-drive-failure-root","mimeType":"application/vnd.google-apps.folder","trashed":false}',
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files' &&
          request.url.queryParameters['q']?.contains("name = 'Backup now'") ==
              true) {
        return http.Response('{"files":[]}', 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/drive/v3/files') {
        return http.Response('{"id":"m03-w1-drive-failure-category"}', 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/upload/drive/v3/files') {
        return http.Response(
          '{"error":{"message":"injected Drive upload rejection"}}',
          503,
        );
      }
      return http.Response('{"files":[]}', 200);
    });

    await http.runWithClient(
      () => expectLater(
        GoogleDriveBackupService.createBackupNow(
          fixture.store,
          settings: settings,
        ),
        throwsA(anything),
      ),
      () => client,
    );

    expect(requests, contains('/upload/drive/v3/files'));
    expect(
      LocalDatabaseService.getString('google_drive_backup_last_success_v1'),
      previousSuccess,
    );
    expect(GoogleDriveBackupService.status.value.lastError, isNotEmpty);
  });
}
