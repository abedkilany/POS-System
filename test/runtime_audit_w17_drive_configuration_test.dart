import 'package:flutter_test/flutter_test.dart';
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
}
