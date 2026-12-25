import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('automatic Drive backup skips a configured client without reads or writes',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    const seeded = GoogleDriveBackupSettings(
      enabled: true,
      clientId: 'm03-drive-boundary-client',
      clientSecret: 'm03-drive-boundary-secret',
      folderId: 'm03-drive-boundary-folder',
      refreshToken: 'm03-drive-boundary-refresh',
      accessToken: 'm03-drive-boundary-access',
      accessTokenExpiresAt: null,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await GoogleDriveBackupService.saveSettings(seeded);
    final settingsBefore = await GoogleDriveBackupService.loadSettings();
    final identityBefore = fixture.store.runtime.identity.toJson();
    final lastSuccessBefore = GoogleDriveBackupService.lastSuccessAt();
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{}', 200);
    });

    await http.runWithClient(
      () => GoogleDriveBackupService.runDueBackup(fixture.store),
      () => client,
    );

    expect(requests, isEmpty);
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(GoogleDriveBackupService.lastSuccessAt(), lastSuccessBefore);
    final settingsAfter = await GoogleDriveBackupService.loadSettings();
    expect(settingsAfter.enabled, settingsBefore.enabled);
    expect(settingsAfter.clientId, settingsBefore.clientId);
    expect(settingsAfter.clientSecret, settingsBefore.clientSecret);
    expect(settingsAfter.folderId, settingsBefore.folderId);
    expect(settingsAfter.refreshToken, settingsBefore.refreshToken);
    expect(settingsAfter.accessToken, settingsBefore.accessToken);
  });
}
