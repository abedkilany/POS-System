import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('late disconnect write failure exposes partial Drive settings update',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await GoogleDriveBackupService.saveSettings(
      const GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'm03-w1-disconnect-client-id',
        clientSecret: 'm03-w1-disconnect-client-secret',
        folderId: 'm03-w1-disconnect-folder',
        refreshToken: 'm03-w1-disconnect-refresh-token',
        accessToken: 'm03-w1-disconnect-access-token',
        accessTokenExpiresAt: null,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ),
    );
    final before = await GoogleDriveBackupService.loadSettings();
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_w1_fail_drive_disconnect_monthly_count
      BEFORE INSERT ON settings
      WHEN NEW.key = 'google_drive_backup_monthly_count_v1'
      BEGIN SELECT RAISE(ABORT, 'injected late Drive disconnect failure'); END;
    ''');

    await expectLater(
      GoogleDriveBackupService.disconnect(),
      throwsA(anything),
    );

    final after = await GoogleDriveBackupService.loadSettings();
    expect(before.enabled, isTrue);
    expect(before.refreshToken, 'm03-w1-disconnect-refresh-token');
    expect(after.enabled, isFalse);
    expect(after.refreshToken, isEmpty);
    expect(after.accessToken, isEmpty);
    expect(after.clientId, before.clientId);
    expect(after.monthlyCount, before.monthlyCount);
  });
}
