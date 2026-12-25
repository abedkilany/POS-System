import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('automatic Google Drive due check does not back up a Client store',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.directConnected,
    );
    addTearDown(fixture.close);
    await GoogleDriveBackupService.saveSettings(
      const GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'm03-w1-google-drive-client-id',
        clientSecret: 'm03-w1-google-drive-client-secret',
        folderId: 'm03-w1-google-drive-folder',
        refreshToken: 'm03-w1-google-drive-refresh-token',
        accessToken: '',
        accessTokenExpiresAt: null,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ),
    );
    GoogleDriveBackupService.status.value = const GoogleDriveBackupStatus(
      isRunning: false,
      message: 'precheck marker',
    );

    await GoogleDriveBackupService.runDueBackup(fixture.store);

    expect(GoogleDriveBackupService.status.value.message, 'precheck marker');
    expect(GoogleDriveBackupService.status.value.isRunning, isFalse);
    expect(GoogleDriveBackupService.lastSuccessAt(), isNull);
    expect(
      LocalDatabaseService.getString('google_drive_backup_enabled_v1'),
      'true',
    );
    expect(
      (await GoogleDriveBackupService.loadSettings()).refreshToken,
      'm03-w1-google-drive-refresh-token',
    );
  });
}
