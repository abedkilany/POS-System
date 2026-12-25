import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-032 replaying manual Drive backup uploads a second archive',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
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

    final uploads = <http.Request>[];
    var createdId = 0;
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
      if (request.method == 'POST' &&
          request.url.path == '/upload/drive/v3/files') {
        uploads.add(request);
        createdId += 1;
        return http.Response('{"id":"m03-replay-$createdId"}', 200);
      }
      return http.Response('unexpected request: ${request.method} ${request.url}',
          404);
    });

    final ids = await http.runWithClient(
      () async => <String>[
        await GoogleDriveBackupService.createBackupNow(
          fixture.store,
          reason: 'manual',
        ),
        await GoogleDriveBackupService.createBackupNow(
          fixture.store,
          reason: 'manual',
        ),
      ],
      () => client,
    );

    expect(ids, <String>['m03-replay-1', 'm03-replay-2']);
    expect(uploads, hasLength(2));
    final firstMultipart = latin1.decode(uploads[0].bodyBytes);
    final replayMultipart = latin1.decode(uploads[1].bodyBytes);
    expect(firstMultipart, contains('"parents":["m03-manual-folder"]'));
    expect(replayMultipart, contains('"parents":["m03-manual-folder"]'));
    expect(firstMultipart, contains('ventio_manual_'));
    expect(replayMultipart, contains('ventio_manual_'));
    expect(uploads[0].headers['idempotency-key'], isNull);
    expect(uploads[1].headers['idempotency-key'], isNull);
    expect(GoogleDriveBackupService.lastSuccessAt(), isNotNull);
  });
}
