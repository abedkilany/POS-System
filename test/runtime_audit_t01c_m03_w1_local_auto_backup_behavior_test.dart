import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('background local backup leaves client devices without a backup artifact',
      () async {
    final fixture = await M03Fixture.open(role: DeviceRole.client);
    final backupRoot = await Directory.systemTemp.createTemp('m03-client-backup-');
    addTearDown(() => backupRoot.delete(recursive: true));
    await LocalAutoBackupService.saveSettings(
      LocalAutoBackupSettings(
        enabled: true,
        locationPath: backupRoot.path,
        dailyCount: 2,
        weeklyCount: 2,
        monthlyCount: 2,
      ),
    );

    await LocalAutoBackupService.runDueBackup(fixture.store);

    expect(await backupRoot.list(recursive: true).toList(), isEmpty);
    expect(LocalAutoBackupService.lastSuccessAt(), isNull);
  });
}
