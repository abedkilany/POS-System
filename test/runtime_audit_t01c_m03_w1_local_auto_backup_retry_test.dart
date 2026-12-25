import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('due local backup replay reuses today’s daily artifact', () async {
    final directory = await Directory.systemTemp.createTemp('m03-auto-retry-');
    addTearDown(() => directory.delete(recursive: true));
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final settings = LocalAutoBackupSettings(
      enabled: true,
      locationPath: directory.path,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await LocalAutoBackupService.saveSettings(settings);

    final firstArtifact = await LocalAutoBackupService.createBackupNow(
      fixture.store,
      settings: settings,
      reason: 'auto',
    );
    final successBeforeReplay = LocalAutoBackupService.lastSuccessAt();
    expect(await firstArtifact.exists(), isTrue);
    expect(await firstArtifact.parent.list().length, 1);

    await LocalAutoBackupService.runDueBackup(fixture.store);

    expect(await firstArtifact.parent.list().length, 1);
    expect(LocalAutoBackupService.lastSuccessAt(), successBeforeReplay);
  });
}
