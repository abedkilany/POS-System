import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Drive disconnect state survives a fresh app and SQLite reopen',
      () async {
    final directory = Directory.systemTemp.createTempSync('m03-drive-restart-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    final secureStorage = <String, String>{};
    final first = await M03Fixture.open(
      file: databaseFile,
      secureStorageValues: secureStorage,
    );
    await GoogleDriveBackupService.saveSettings(
      GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'm03-restart-client',
        clientSecret: 'm03-restart-secret',
        folderId: 'm03-restart-folder',
        refreshToken: 'm03-restart-refresh',
        accessToken: 'm03-restart-access',
        accessTokenExpiresAt: DateTime.utc(2030, 1, 2, 3, 4, 5),
        dailyCount: 4,
        weeklyCount: 2,
        monthlyCount: 1,
      ),
    );
    await GoogleDriveBackupService.disconnect();
    await first.close();

    await M03Fixture.open(
      file: databaseFile,
      secureStorageValues: secureStorage,
    );
    final reopened = await GoogleDriveBackupService.loadSettings();

    expect(reopened.enabled, isFalse);
    expect(reopened.clientId, 'm03-restart-client');
    expect(reopened.clientSecret, 'm03-restart-secret');
    expect(reopened.folderId, 'm03-restart-folder');
    expect(reopened.refreshToken, isEmpty);
    expect(reopened.accessToken, isEmpty);
    expect(reopened.accessTokenExpiresAt, isNull);
    expect(reopened.dailyCount, 4);
    expect(reopened.weeklyCount, 2);
    expect(reopened.monthlyCount, 1);
  });
}
