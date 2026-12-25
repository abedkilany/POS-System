import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('invalid backup root leaves no artifact or success checkpoint', () async {
    final directory = await Directory.systemTemp.createTemp('m03-auto-failure-');
    addTearDown(() => directory.delete(recursive: true));
    final blocker = File('${directory.path}/not-a-directory');
    await blocker.writeAsString('occupied path');
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final settings = LocalAutoBackupSettings(
      enabled: true,
      locationPath: blocker.path,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await LocalAutoBackupService.saveSettings(settings);
    final successBefore = LocalAutoBackupService.lastSuccessAt();

    await expectLater(
      LocalAutoBackupService.createBackupNow(
        fixture.store,
        settings: settings,
        reason: 'auto',
      ),
      throwsA(isA<FileSystemException>()),
    );

    expect(await blocker.readAsString(), 'occupied path');
    expect(LocalAutoBackupService.lastSuccessAt(), successBefore);
    expect(await Directory('${blocker.path}${Platform.pathSeparator}Daily').exists(),
        isFalse);
  });
}
