import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replaying Create backup now writes another durable manual artifact',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-backup-now-replay-');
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

    final first = await LocalAutoBackupService.createBackupNow(
      fixture.store,
      settings: settings,
      reason: 'manual',
    );
    await Future<void>.delayed(const Duration(seconds: 1));
    final replay = await LocalAutoBackupService.createBackupNow(
      fixture.store,
      settings: settings,
      reason: 'manual',
    );

    final artifacts = await Directory('${directory.path}${Platform.pathSeparator}Backup now')
        .list()
        .where((entity) => entity is File && entity.path.endsWith('.vtb'))
        .toList();
    expect(first.path, isNot(replay.path));
    expect(await first.exists(), isTrue);
    expect(await replay.exists(), isTrue);
    expect(artifacts, hasLength(2));
  });
}
