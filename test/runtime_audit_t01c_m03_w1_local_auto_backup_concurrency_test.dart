import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping local automatic backups reject the second writer',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-auto-concurrent-');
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

    final first = LocalAutoBackupService.createBackupNow(
      fixture.store,
      settings: settings,
      reason: 'auto',
    );
    await expectLater(
      LocalAutoBackupService.createBackupNow(
        fixture.store,
        settings: settings,
        reason: 'auto',
      ),
      throwsA(isA<StateError>()),
    );
    final artifact = await first;

    expect(await artifact.exists(), isTrue);
    expect(await artifact.parent.list().length, 1);
  });
}
