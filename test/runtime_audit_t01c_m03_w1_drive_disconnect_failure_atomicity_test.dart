import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed Drive disconnect leaves disabled settings with old credentials',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const seeded = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-drive-disconnect-client',
      clientSecret: 'm03-drive-disconnect-secret',
      folderId: 'm03-drive-disconnect-folder',
      refreshToken: 'm03-drive-disconnect-refresh',
      accessToken: 'm03-drive-disconnect-access',
      accessTokenExpiresAt: null,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(seeded);
    final before = await GoogleDriveBackupService.loadSettings();
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_w1_fail_drive_disconnect_folder
      BEFORE INSERT ON settings
      WHEN NEW.key = 'google_drive_backup_folder_id_v1'
      BEGIN SELECT RAISE(ABORT, 'injected Drive folder setting failure'); END;
    ''');

    await expectLater(GoogleDriveBackupService.disconnect(), throwsA(anything));

    final after = await GoogleDriveBackupService.loadSettings();
    final enabledRow = await fixture.database.customSelect('''
      SELECT value FROM settings WHERE key = 'google_drive_backup_enabled_v1'
    ''').getSingle();
    expect(enabledRow.read<String>('value'), 'false');
    expect(after.enabled, isFalse);
    expect(after.folderId, before.folderId);
    expect(after.refreshToken, before.refreshToken);
    expect(after.accessToken, before.accessToken);
  });
}
