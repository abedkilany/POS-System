import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('local automatic backup settings and artifact survive app reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-auto-reopen-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    final backupRoot = Directory('${directory.path}/backup');
    var fixture = await M03Fixture.open(file: databaseFile);
    final settings = LocalAutoBackupSettings(
      enabled: true,
      locationPath: backupRoot.path,
      dailyCount: 5,
      weeklyCount: 3,
      monthlyCount: 2,
    );
    await LocalAutoBackupService.saveSettings(settings);
    final artifact = await LocalAutoBackupService.createBackupNow(
      fixture.store,
      settings: settings,
      reason: 'auto',
    );
    final bytesBefore = await artifact.readAsBytes();
    final successBefore = LocalAutoBackupService.lastSuccessAt();

    await fixture.close();
    fixture = await M03Fixture.open(file: databaseFile);
    addTearDown(fixture.close);
    final reopenedSettings = await LocalAutoBackupService.loadSettings();

    expect(reopenedSettings.enabled, isTrue);
    expect(reopenedSettings.locationPath, backupRoot.path);
    expect(reopenedSettings.dailyCount, 5);
    expect(reopenedSettings.weeklyCount, 3);
    expect(reopenedSettings.monthlyCount, 2);
    expect(LocalAutoBackupService.lastSuccessAt(), successBefore);
    expect(await artifact.exists(), isTrue);
    expect(await artifact.readAsBytes(), bytesBefore);
  });
}
