import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping Drive token exchanges keep the successful token state',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-w1-drive-concurrent-client',
      clientSecret: 'm03-w1-drive-concurrent-secret',
      folderId: 'm03-w1-drive-concurrent-folder',
      refreshToken: '',
      accessToken: '',
      accessTokenExpiresAt: null,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(settings);
    final challenge = GoogleDriveAuthorizationChallenge(
      deviceCode: 'm03-w1-concurrent-device-code',
      userCode: 'M03-CONCURRENT',
      verificationUrl: 'https://accounts.google.test/device',
      expiresAt: DateTime.utc(2099),
      intervalSeconds: 5,
    );
    final requests = <http.Request>[];
    final responses = <Completer<http.Response>>[];
    final bothRequestsArrived = Completer<void>();
    final client = MockClient((request) async {
      requests.add(request);
      final response = Completer<http.Response>();
      responses.add(response);
      if (responses.length == 2 && !bothRequestsArrived.isCompleted) {
        bothRequestsArrived.complete();
      }
      return response.future;
    });

    final first = http.runWithClient(
      () => GoogleDriveBackupService.finishAuthorization(settings, challenge),
      () => client,
    );
    final second = http.runWithClient(
      () => GoogleDriveBackupService.finishAuthorization(settings, challenge),
      () => client,
    );
    await bothRequestsArrived.future;
    responses[0].complete(
      http.Response(
        jsonEncode(<String, Object?>{
          'access_token': 'm03-w1-concurrent-access-token',
          'refresh_token': 'm03-w1-concurrent-refresh-token',
          'expires_in': 3600,
        }),
        200,
      ),
    );
    await first;
    responses[1].complete(http.Response('{"error":"invalid_grant"}', 400));
    await expectLater(second, throwsA(anything));

    expect(requests, hasLength(2));
    expect(requests.every((request) => request.url.path == '/token'), isTrue);
    final persisted = await GoogleDriveBackupService.loadSettings();
    expect(persisted.refreshToken, 'm03-w1-concurrent-refresh-token');
    expect(persisted.accessToken, 'm03-w1-concurrent-access-token');
  });
}
