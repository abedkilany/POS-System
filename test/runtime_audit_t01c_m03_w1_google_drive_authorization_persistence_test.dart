import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Drive authorization stores OAuth tokens securely across reopen',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('m03-drive-auth-persistence-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    final secureStorage = <String, String>{};
    var fixture = await M03Fixture.open(
      file: databaseFile,
      secureStorageValues: secureStorage,
    );
    final settings = const GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-w1-drive-oauth-client',
      clientSecret: 'm03-w1-drive-oauth-secret',
      folderId: 'm03-w1-drive-folder',
      refreshToken: '',
      accessToken: '',
      accessTokenExpiresAt: null,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    final challenge = GoogleDriveAuthorizationChallenge(
      deviceCode: 'm03-w1-device-code',
      userCode: 'M03-CODE',
      verificationUrl: 'https://accounts.google.test/device',
      expiresAt: DateTime.utc(2099),
      intervalSeconds: 5,
    );
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(
        jsonEncode(<String, Object?>{
          'access_token': 'm03-w1-access-token',
          'refresh_token': 'm03-w1-refresh-token',
          'expires_in': 3600,
          'token_type': 'Bearer',
        }),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    });

    final connected = await http.runWithClient(
      () => GoogleDriveBackupService.finishAuthorization(settings, challenge),
      () => client,
    );

    expect(requests, hasLength(1));
    expect(requests.single.url.path, '/token');
    expect(requests.single.body, contains('m03-w1-device-code'));
    expect(connected.refreshToken, 'm03-w1-refresh-token');
    expect(connected.accessToken, 'm03-w1-access-token');
    expect(
      LocalDatabaseService.getString('google_drive_backup_refresh_token_v1'),
      isNull,
    );
    expect(
      LocalDatabaseService.getString('google_drive_backup_access_token_v1'),
      isNull,
    );
    expect(
      await LocalDatabaseService.readSecureString(
        'google_drive_backup_refresh_token_v1',
      ),
      'm03-w1-refresh-token',
    );
    expect(
      await LocalDatabaseService.readSecureString(
        'google_drive_backup_access_token_v1',
      ),
      'm03-w1-access-token',
    );

    await fixture.close();
    fixture = await M03Fixture.open(
      file: databaseFile,
      secureStorageValues: secureStorage,
    );
    addTearDown(fixture.close);
    final reopened = await GoogleDriveBackupService.loadSettings();
    expect(reopened.enabled, isTrue);
    expect(reopened.clientId, settings.clientId);
    expect(reopened.refreshToken, 'm03-w1-refresh-token');
    expect(reopened.accessToken, 'm03-w1-access-token');
  });
}
