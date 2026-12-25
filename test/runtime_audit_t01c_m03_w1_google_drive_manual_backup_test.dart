import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('manual Google Drive backup uploads an archive and records success',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-w1-google-drive-client',
      clientSecret: '',
      folderId: 'm03-w1-google-root-folder',
      refreshToken: '',
      accessToken: 'm03-w1-google-drive-access-token',
      accessTokenExpiresAt: DateTime.utc(2099, 1, 1),
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(settings);
    final requests = <http.Request>[];
    var uploadedBody = <int>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.host != 'www.googleapis.com') {
        return http.Response('unexpected host', 404);
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files/m03-w1-google-root-folder') {
        return http.Response(
          '{"id":"m03-w1-google-root-folder","mimeType":"application/vnd.google-apps.folder","trashed":false}',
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
        final metadata = jsonDecode(request.body) as Map<String, dynamic>;
        expect(metadata['name'], 'Backup now');
        expect(metadata['parents'], <String>['m03-w1-google-root-folder']);
        return http.Response('{"id":"m03-w1-google-backup-now-folder"}', 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/upload/drive/v3/files') {
        uploadedBody = request.bodyBytes;
        return http.Response('{"id":"m03-w1-google-uploaded-backup"}', 200);
      }
      return http.Response('{"files":[]}', 200);
    });

    late String uploadedId;
    await http.runWithClient(() async {
      uploadedId = await GoogleDriveBackupService.createBackupNow(
        fixture.store,
        settings: settings,
      );
    }, () => client);

    expect(uploadedId, 'm03-w1-google-uploaded-backup');
    expect(
      requests.any((request) =>
          request.url.path == '/upload/drive/v3/files' &&
          request.headers['content-type']?.contains('multipart/related') ==
              true),
      isTrue,
    );
    expect(String.fromCharCodes(uploadedBody), contains('PK\u0003\u0004'));
    expect(
      DateTime.tryParse(
        LocalDatabaseService.getString('google_drive_backup_last_success_v1') ??
            '',
      ),
      isNotNull,
    );
  });
}
