import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping Drive disconnects converge on disabled unauthenticated state',
      () async {
    await M03Fixture.open();
    await GoogleDriveBackupService.saveSettings(
      GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'm03-concurrent-client',
        clientSecret: 'm03-concurrent-secret',
        folderId: 'm03-concurrent-folder',
        refreshToken: 'm03-concurrent-refresh',
        accessToken: 'm03-concurrent-access',
        accessTokenExpiresAt: DateTime.utc(2030, 5, 6, 7, 8, 9),
        dailyCount: 5,
        weeklyCount: 2,
        monthlyCount: 1,
      ),
    );

    await Future.wait<void>([
      GoogleDriveBackupService.disconnect(),
      GoogleDriveBackupService.disconnect(),
    ]);
    final settings = await GoogleDriveBackupService.loadSettings();

    expect(settings.enabled, isFalse);
    expect(settings.clientId, 'm03-concurrent-client');
    expect(settings.clientSecret, 'm03-concurrent-secret');
    expect(settings.folderId, 'm03-concurrent-folder');
    expect(settings.refreshToken, isEmpty);
    expect(settings.accessToken, isEmpty);
    expect(settings.accessTokenExpiresAt, isNull);
    expect(settings.dailyCount, 5);
    expect(settings.weeklyCount, 2);
    expect(settings.monthlyCount, 1);
  });
}
