import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-032 overlapping manual Drive backups admit one upload',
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

    final uploadSeen = Completer<void>();
    final releaseUpload = Completer<void>();
    final uploads = <http.Request>[];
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
        if (!uploadSeen.isCompleted) uploadSeen.complete();
        await releaseUpload.future;
        return http.Response('{"id":"m03-single-upload"}', 200);
      }
      return http.Response('unexpected request: ${request.method} ${request.url}',
          404);
    });

    final first = http.runWithClient(
      () => GoogleDriveBackupService.createBackupNow(
        fixture.store,
        reason: 'manual',
      ),
      () => client,
    );
    await uploadSeen.future;
    try {
      await http.runWithClient(
        () => expectLater(
          GoogleDriveBackupService.createBackupNow(
            fixture.store,
            reason: 'manual',
          ),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('already running'),
            ),
          ),
        ),
        () => client,
      );
    } finally {
      if (!releaseUpload.isCompleted) releaseUpload.complete();
    }
    await expectLater(first, completion('m03-single-upload'));

    expect(uploads, hasLength(1));
    expect(GoogleDriveBackupService.lastSuccessAt(), isNotNull);
  });
}
