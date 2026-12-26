import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('automatic Google Drive backup sends daily and retention artifacts',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-w1-drive-auto-client',
      clientSecret: '',
      folderId: 'm03-w1-drive-auto-root',
      refreshToken: '',
      accessToken: 'm03-w1-drive-auto-token',
      accessTokenExpiresAt: DateTime.utc(2099, 1, 1),
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(settings);
    final createdFolders = <String>[];
    final uploadedBodies = <String>[];
    var uploadNumber = 0;
    final client = MockClient((request) async {
      if (request.url.host != 'www.googleapis.com') {
        return http.Response('unexpected host', 404);
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files/m03-w1-drive-auto-root') {
        return http.Response(
          '{"id":"m03-w1-drive-auto-root","mimeType":"application/vnd.google-apps.folder","trashed":false}',
          200,
        );
      }
      if (request.method == 'GET' && request.url.path == '/drive/v3/files') {
        return http.Response('{"files":[]}', 200);
      }
      if (request.method == 'POST' && request.url.path == '/drive/v3/files') {
        final metadata = jsonDecode(request.body) as Map<String, dynamic>;
        final name = metadata['name']?.toString() ?? '';
        createdFolders.add(name);
        return http.Response('{"id":"m03-w1-drive-$name"}', 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/upload/drive/v3/files') {
        uploadedBodies.add(String.fromCharCodes(request.bodyBytes));
        uploadNumber += 1;
        return http.Response('{"id":"m03-w1-drive-auto-$uploadNumber"}', 200);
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

    expect(uploadedId, 'm03-w1-drive-auto-1');
    expect(createdFolders, containsAll(<String>['Daily', 'Weekly', 'Monthly']));
    expect(uploadedBodies, hasLength(3));
    expect(uploadedBodies[0], contains('ventio_daily_'));
    expect(uploadedBodies[1], contains('ventio_weekly_'));
    expect(uploadedBodies[2], contains('ventio_monthly_'));
    expect(
      LocalDatabaseService.getString('google_drive_backup_last_success_v1'),
      isNotNull,
    );
  });
}
