import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('Drive schedule persists while OAuth credentials stay in secure storage',
      () async {
    await support.readyPhase5SqliteStore();
    final expiry = DateTime.utc(2027, 3, 4, 5, 6, 7);
    await GoogleDriveBackupService.saveSettings(
      GoogleDriveBackupSettings(
        enabled: true,
        clientId: ' fixture-client-id ',
        clientSecret: ' fixture-client-secret ',
        folderId: ' fixture-folder-id ',
        refreshToken: ' fixture-refresh-token ',
        accessToken: ' fixture-access-token ',
        accessTokenExpiresAt: expiry,
        dailyCount: 6,
        weeklyCount: 3,
        monthlyCount: 2,
      ),
    );

    final reloaded = await GoogleDriveBackupService.loadSettings();

    expect(reloaded.enabled, isTrue);
    expect(reloaded.clientId, 'fixture-client-id');
    expect(reloaded.clientSecret, 'fixture-client-secret');
    expect(reloaded.folderId, 'fixture-folder-id');
    expect(reloaded.refreshToken, 'fixture-refresh-token');
    expect(reloaded.accessToken, 'fixture-access-token');
    expect(reloaded.accessTokenExpiresAt, expiry);
    expect(reloaded.dailyCount, 6);
    expect(reloaded.weeklyCount, 3);
    expect(reloaded.monthlyCount, 2);
    expect(reloaded.isAuthorized, isTrue);

    expect(LocalDatabaseService.getString('google_drive_backup_client_id_v1'),
        'fixture-client-id');
    expect(LocalDatabaseService.getString('google_drive_backup_folder_id_v1'),
        'fixture-folder-id');
    expect(
      LocalDatabaseService.getString('google_drive_backup_client_secret_v1'),
      isNull,
    );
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
          'google_drive_backup_client_secret_v1'),
      'fixture-client-secret',
    );
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_refresh_token_v1'),
      'fixture-refresh-token',
    );
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_access_token_v1'),
      'fixture-access-token',
    );
  });

  test('Drive disconnect clears local authorization but retains configuration',
      () async {
    await support.readyPhase5SqliteStore();
    await GoogleDriveBackupService.saveSettings(
      GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'fixture-client-id',
        clientSecret: 'fixture-client-secret',
        folderId: 'fixture-folder-id',
        refreshToken: 'fixture-refresh-token',
        accessToken: 'fixture-access-token',
        accessTokenExpiresAt: DateTime.utc(2027, 3, 4),
        dailyCount: 8,
        weeklyCount: 5,
        monthlyCount: 3,
      ),
    );

    await GoogleDriveBackupService.disconnect();
    await GoogleDriveBackupService.disconnect();
    final afterDisconnect = await GoogleDriveBackupService.loadSettings();

    expect(afterDisconnect.enabled, isFalse);
    expect(afterDisconnect.isAuthorized, isFalse);
    expect(afterDisconnect.refreshToken, isEmpty);
    expect(afterDisconnect.accessToken, isEmpty);
    expect(afterDisconnect.accessTokenExpiresAt, isNull);
    expect(afterDisconnect.clientId, 'fixture-client-id');
    expect(afterDisconnect.clientSecret, 'fixture-client-secret');
    expect(afterDisconnect.folderId, 'fixture-folder-id');
    expect(afterDisconnect.dailyCount, 8);
    expect(afterDisconnect.weeklyCount, 5);
    expect(afterDisconnect.monthlyCount, 3);
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_refresh_token_v1'),
      isNull,
    );
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_access_token_v1'),
      isNull,
    );
  });

  test('saving blank Drive credentials clears only local secret material',
      () async {
    await support.readyPhase5SqliteStore();
    await GoogleDriveBackupService.saveSettings(
      GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'fixture-client-id',
        clientSecret: 'fixture-client-secret',
        folderId: 'fixture-folder-id',
        refreshToken: 'fixture-refresh-token',
        accessToken: 'fixture-access-token',
        accessTokenExpiresAt: DateTime.utc(2027, 3, 4),
        dailyCount: 4,
        weeklyCount: 2,
        monthlyCount: 1,
      ),
    );

    await GoogleDriveBackupService.saveSettings(
      const GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'fixture-client-id',
        clientSecret: '   ',
        folderId: 'fixture-folder-id',
        refreshToken: '  ',
        accessToken: '',
        accessTokenExpiresAt: null,
        dailyCount: 4,
        weeklyCount: 2,
        monthlyCount: 1,
      ),
    );
    final reloaded = await GoogleDriveBackupService.loadSettings();

    expect(reloaded.enabled, isTrue);
    expect(reloaded.isAuthorized, isFalse);
    expect(reloaded.clientId, 'fixture-client-id');
    expect(reloaded.folderId, 'fixture-folder-id');
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_client_secret_v1'),
      isNull,
    );
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_refresh_token_v1'),
      isNull,
    );
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_access_token_v1'),
      isNull,
    );
  });

  test('legacy Drive token migrates once from scalar storage to secure storage',
      () async {
    await support.readyPhase5SqliteStore();
    await LocalDatabaseService.setString(
      'google_drive_backup_refresh_token_v1',
      'legacy-refresh-token',
    );

    final firstRead = await GoogleDriveBackupService.loadSettings();
    final secondRead = await GoogleDriveBackupService.loadSettings();

    expect(firstRead.refreshToken, 'legacy-refresh-token');
    expect(secondRead.refreshToken, 'legacy-refresh-token');
    expect(
      LocalDatabaseService.getString('google_drive_backup_refresh_token_v1'),
      isNull,
    );
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_refresh_token_v1'),
      'legacy-refresh-token',
    );
  });

  test('Drive authorization rejects a blank client ID before HTTP dispatch',
      () async {
    await support.readyPhase5SqliteStore();
    var requestCount = 0;
    const settings = GoogleDriveBackupSettings(
      enabled: false,
      clientId: '   ',
      clientSecret: '',
      folderId: '',
      refreshToken: '',
      accessToken: '',
      accessTokenExpiresAt: null,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );

    await runWithClient(
      () async {
        await expectLater(
          GoogleDriveBackupService.startAuthorization(settings),
          throwsA(isA<StateError>().having(
            (error) => error.message,
            'message',
            'Google Drive Client ID is required.',
          )),
        );
      },
      () => MockClient((request) async {
        requestCount += 1;
        return http.Response('{}', 200);
      }),
    );

    expect(requestCount, 0);
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_refresh_token_v1'),
      isNull,
    );
  });

  test('OAuth start failure leaves local authorization state unchanged',
      () async {
    await support.readyPhase5SqliteStore();
    final settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'fixture-client-id',
      clientSecret: 'fixture-client-secret',
      folderId: 'fixture-folder-id',
      refreshToken: '',
      accessToken: '',
      accessTokenExpiresAt: null,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(settings);
    final requests = <http.Request>[];

    await runWithClient(
      () async {
        await expectLater(
          GoogleDriveBackupService.startAuthorization(settings),
          throwsA(isA<StateError>().having(
            (error) => error.message,
            'message',
            'invalid_client',
          )),
        );
      },
      () => MockClient((request) async {
        requests.add(request);
        return http.Response('{"error":"invalid_client"}', 400);
      }),
    );

    expect(requests, hasLength(1));
    expect(requests.single.method, 'POST');
    expect(requests.single.url.host, 'oauth2.googleapis.com');
    expect(requests.single.url.path, '/device/code');
    expect(requests.single.bodyFields['client_id'], 'fixture-client-id');
    expect(
      requests.single.bodyFields['scope'],
      'https://www.googleapis.com/auth/drive.file',
    );
    expect(requests.single.bodyFields.containsKey('client_secret'), isFalse);

    final reloaded = await GoogleDriveBackupService.loadSettings();
    expect(reloaded.enabled, isTrue);
    expect(reloaded.clientId, 'fixture-client-id');
    expect(reloaded.clientSecret, 'fixture-client-secret');
    expect(reloaded.folderId, 'fixture-folder-id');
    expect(reloaded.isAuthorized, isFalse);
    expect(reloaded.accessTokenExpiresAt, isNull);
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_refresh_token_v1'),
      isNull,
    );
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_access_token_v1'),
      isNull,
    );
  });

  test('Drive backup upload failure is surfaced without recording success',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'fixture-client-id',
      clientSecret: 'fixture-client-secret',
      folderId: 'fixture-root-folder',
      refreshToken: 'fixture-refresh-token',
      accessToken: 'fixture-access-token',
      accessTokenExpiresAt: DateTime.now().add(const Duration(hours: 1)),
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(settings);
    final requests = <http.Request>[];

    await runWithClient(
      () async {
        await expectLater(
          GoogleDriveBackupService.createBackupNow(store, settings: settings),
          throwsA(isA<StateError>().having(
            (error) => error.message,
            'message',
            'synthetic upload failure',
          )),
        );
      },
      () => MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET' &&
            request.url.path == '/drive/v3/files/fixture-root-folder') {
          return http.Response(
            '{"id":"fixture-root-folder","mimeType":"application/vnd.google-apps.folder","trashed":false}',
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/drive/v3/files') {
          return http.Response('{"files":[]}', 200);
        }
        if (request.method == 'POST' &&
            request.url.path == '/drive/v3/files') {
          return http.Response('{"id":"fixture-manual-folder"}', 200);
        }
        if (request.method == 'POST' &&
            request.url.path == '/upload/drive/v3/files') {
          return http.Response(
            '{"error":{"message":"synthetic upload failure"}}',
            500,
          );
        }
        return http.Response('{"error":"unexpected fixture request"}', 500);
      }),
    );

    final upload = requests.last;
    expect(upload.method, 'POST');
    expect(upload.url.host, 'www.googleapis.com');
    expect(upload.url.path, '/upload/drive/v3/files');
    expect(upload.headers['Authorization'], 'Bearer fixture-access-token');
    expect(upload.headers['Content-Type'], contains('multipart/related'));
    expect(upload.bodyBytes, isNotEmpty);
    expect(
      LocalDatabaseService.getString('google_drive_backup_last_success_v1'),
      isNull,
    );
  });

  test('Drive download requires local authorization and maps a mock 404',
      () async {
    await support.readyPhase5SqliteStore();
    final requests = <http.Request>[];
    const unauthorized = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'fixture-client-id',
      clientSecret: 'fixture-client-secret',
      folderId: 'fixture-folder-id',
      refreshToken: '',
      accessToken: '',
      accessTokenExpiresAt: null,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    final authorized = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'fixture-client-id',
      clientSecret: 'fixture-client-secret',
      folderId: 'fixture-folder-id',
      refreshToken: '',
      accessToken: 'fixture-access-token',
      accessTokenExpiresAt: DateTime.now().add(const Duration(hours: 1)),
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    const file = GoogleDriveBackupFile(
      id: 'fixture-drive-file-id',
      name: 'fixture-backup.vtb',
      category: 'Daily',
    );

    await runWithClient(
      () async {
        await expectLater(
          GoogleDriveBackupService.downloadBackupFile(
            file,
            settings: unauthorized,
          ),
          throwsA(isA<StateError>().having(
            (error) => error.message,
            'message',
            'Google Drive is not authorized yet.',
          )),
        );
        await expectLater(
          GoogleDriveBackupService.downloadBackupFile(
            file,
            settings: authorized,
          ),
          throwsA(isA<StateError>().having(
            (error) => error.message,
            'message',
            'synthetic file not found',
          )),
        );
      },
      () => MockClient((request) async {
        requests.add(request);
        return http.Response(
          '{"error":{"message":"synthetic file not found"}}',
          404,
        );
      }),
    );

    expect(requests, hasLength(1));
    expect(requests.single.method, 'GET');
    expect(requests.single.url.host, 'www.googleapis.com');
    expect(requests.single.url.path,
        '/drive/v3/files/fixture-drive-file-id');
    expect(requests.single.url.queryParameters['alt'], 'media');
    expect(requests.single.headers['Authorization'],
        'Bearer fixture-access-token');
  });

  test('Drive backup refuses a client before making a Drive request',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.runtime.updateIdentity(store.runtime.identity.copyWith(
      deviceRole: DeviceRole.client,
      hostDeviceId: 'DV-W17-HOST',
    ));
    var requestCount = 0;
    final settings = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'fixture-client-id',
      clientSecret: 'fixture-client-secret',
      folderId: 'fixture-folder-id',
      refreshToken: 'fixture-refresh-token',
      accessToken: 'fixture-access-token',
      accessTokenExpiresAt: DateTime.now().add(const Duration(hours: 1)),
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );

    await runWithClient(
      () async {
        await expectLater(
          GoogleDriveBackupService.createBackupNow(store, settings: settings),
          throwsA(isA<StateError>().having(
            (error) => error.message,
            'message',
            'Google Drive backup is only available on the Host device.',
          )),
        );
      },
      () => MockClient((request) async {
        requestCount += 1;
        return http.Response('{}', 200);
      }),
    );

    expect(requestCount, 0);
  });
}
