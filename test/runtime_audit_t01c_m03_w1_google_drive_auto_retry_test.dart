import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('automatic Google Drive upload retry leaves one artifact per cadence',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-w1-drive-retry-client',
      clientSecret: '',
      folderId: 'm03-w1-drive-retry-root',
      refreshToken: '',
      accessToken: 'm03-w1-drive-retry-token',
      accessTokenExpiresAt: DateTime.utc(2099, 1, 1),
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(settings);
    final folders = <String, String>{};
    final remoteFiles = <Map<String, String>>[];
    final uploadAttempts = <String>[];
    var uploadFailureInjected = false;
    final client = MockClient((request) async {
      if (request.url.host != 'www.googleapis.com') {
        return http.Response('unexpected host', 404);
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files/m03-w1-drive-retry-root') {
        return http.Response(
          '{"id":"m03-w1-drive-retry-root","mimeType":"application/vnd.google-apps.folder","trashed":false}',
          200,
        );
      }
      if (request.method == 'GET' && request.url.path == '/drive/v3/files') {
        final query = request.url.queryParameters['q'] ?? '';
        final matches = remoteFiles.where((file) {
          final name = file['name'] ?? '';
          return query.contains("name = '$name'") ||
              (query.contains("name contains '.vtb'") &&
                  name.endsWith('.vtb'));
        }).toList(growable: false);
        return http.Response(
          jsonEncode(<String, Object?>{'files': matches}),
          200,
        );
      }
      if (request.method == 'POST' && request.url.path == '/drive/v3/files') {
        final metadata = jsonDecode(request.body) as Map<String, dynamic>;
        final name = metadata['name']?.toString() ?? '';
        final id = 'm03-w1-drive-retry-folder-${folders.length + 1}';
        folders[name] = id;
        remoteFiles.add(<String, String>{
          'id': id,
          'name': name,
          'mimeType': 'application/vnd.google-apps.folder',
        });
        return http.Response(jsonEncode(<String, String>{'id': id}), 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/upload/drive/v3/files') {
        final body = String.fromCharCodes(request.bodyBytes);
        final metadataStart = body.indexOf('\r\n\r\n') + 4;
        final metadataEnd = body.indexOf('\r\n', metadataStart);
        final metadata = jsonDecode(body.substring(metadataStart, metadataEnd))
            as Map<String, dynamic>;
        final name = metadata['name']?.toString() ?? '';
        uploadAttempts.add(name);
        if (!uploadFailureInjected) {
          uploadFailureInjected = true;
          return http.Response(
            '{"error":{"message":"injected first upload failure"}}',
            503,
          );
        }
        final id = 'm03-w1-drive-retry-upload-${remoteFiles.length + 1}';
        remoteFiles.add(<String, String>{
          'id': id,
          'name': name,
          'mimeType': 'application/octet-stream',
        });
        return http.Response(jsonEncode(<String, String>{'id': id}), 200);
      }
      return http.Response('{"files":[]}', 200);
    });

    await http.runWithClient(
      () => expectLater(
        GoogleDriveBackupService.createBackupNow(
          fixture.store,
          settings: settings,
          reason: 'auto',
        ),
        throwsA(anything),
      ),
      () => client,
    );
    expect(
      LocalDatabaseService.getString('google_drive_backup_last_success_v1'),
      isNull,
    );

    late String uploadedId;
    await http.runWithClient(() async {
      uploadedId = await GoogleDriveBackupService.createBackupNow(
        fixture.store,
        settings: settings,
        reason: 'auto',
      );
    }, () => client);

    expect(uploadAttempts, hasLength(4));
    expect(uploadAttempts[0], startsWith('ventio_daily_'));
    expect(uploadAttempts[1], startsWith('ventio_daily_'));
    expect(
      remoteFiles.where((file) => file['name']?.endsWith('.vtb') == true),
      hasLength(3),
    );
    expect(folders.keys, containsAll(<String>['Daily', 'Weekly', 'Monthly']));
    expect(uploadedId, startsWith('m03-w1-drive-retry-upload-'));
    expect(
      LocalDatabaseService.getString('google_drive_backup_last_success_v1'),
      isNotNull,
    );
  });
}
