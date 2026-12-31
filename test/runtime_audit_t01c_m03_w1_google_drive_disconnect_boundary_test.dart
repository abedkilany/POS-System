import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Drive disconnect tolerates invalid schedule counts and clears auth',
      () async {
    await M03Fixture.open();
    await LocalDatabaseService.setString(
      'google_drive_backup_enabled_v1',
      'true',
    );
    await LocalDatabaseService.setString(
      'google_drive_backup_client_id_v1',
      'm03-client-id',
    );
    await LocalDatabaseService.setString(
      'google_drive_backup_folder_id_v1',
      'm03-drive-folder',
    );
    await LocalDatabaseService.setString(
      'google_drive_backup_daily_count_v1',
      'not-an-integer',
    );
    await LocalDatabaseService.setString(
      'google_drive_backup_weekly_count_v1',
      '0',
    );
    await LocalDatabaseService.setString(
      'google_drive_backup_monthly_count_v1',
      '-4',
    );
    await LocalDatabaseService.setSecureString(
      'google_drive_backup_refresh_token_v1',
      'm03-refresh-token',
    );
    await LocalDatabaseService.setSecureString(
      'google_drive_backup_access_token_v1',
      'm03-access-token',
    );
    await LocalDatabaseService.setString(
      'google_drive_backup_access_token_expires_at_v1',
      '2030-01-02T03:04:05Z',
    );

    await GoogleDriveBackupService.disconnect();
    final settings = await GoogleDriveBackupService.loadSettings();

    expect(settings.enabled, isFalse);
    expect(settings.clientId, 'm03-client-id');
    expect(settings.folderId, 'm03-drive-folder');
    expect(settings.refreshToken, isEmpty);
    expect(settings.accessToken, isEmpty);
    expect(settings.accessTokenExpiresAt, isNull);
    expect(settings.dailyCount, GoogleDriveBackupService.defaultDailyCount);
    expect(settings.weeklyCount, GoogleDriveBackupService.defaultWeeklyCount);
    expect(settings.monthlyCount, GoogleDriveBackupService.defaultMonthlyCount);
  });
}
