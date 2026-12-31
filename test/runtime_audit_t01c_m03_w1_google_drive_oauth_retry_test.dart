import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed replay of consumed Drive device code keeps saved tokens',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-w1-drive-retry-client',
      clientSecret: 'm03-w1-drive-retry-secret',
      folderId: 'm03-w1-drive-retry-folder',
      refreshToken: 'm03-w1-prior-refresh-token',
      accessToken: 'm03-w1-prior-access-token',
      accessTokenExpiresAt: null,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(settings);
    final challenge = GoogleDriveAuthorizationChallenge(
      deviceCode: 'm03-w1-single-use-device-code',
      userCode: 'M03-RETRY',
      verificationUrl: 'https://accounts.google.test/device',
      expiresAt: DateTime.utc(2099),
      intervalSeconds: 5,
    );
    var tokenRequests = 0;
    final client = MockClient((request) async {
      tokenRequests += 1;
      if (tokenRequests == 1) {
        return http.Response(
          jsonEncode(<String, Object?>{
            'access_token': 'm03-w1-authorized-access-token',
            'refresh_token': 'm03-w1-authorized-refresh-token',
            'expires_in': 3600,
          }),
          200,
        );
      }
      return http.Response('{"error":"invalid_grant"}', 400);
    });

    await http.runWithClient(
      () => GoogleDriveBackupService.finishAuthorization(settings, challenge),
      () => client,
    );
    await expectLater(
      http.runWithClient(
        () => GoogleDriveBackupService.finishAuthorization(settings, challenge),
        () => client,
      ),
      throwsA(anything),
    );

    expect(tokenRequests, 2);
    expect(
      (await GoogleDriveBackupService.loadSettings()).refreshToken,
      'm03-w1-authorized-refresh-token',
    );
    expect(
      (await GoogleDriveBackupService.loadSettings()).accessToken,
      'm03-w1-authorized-access-token',
    );
    expect(
      await LocalDatabaseService.readSecureString(
        'google_drive_backup_refresh_token_v1',
      ),
      'm03-w1-authorized-refresh-token',
    );
  });
}
