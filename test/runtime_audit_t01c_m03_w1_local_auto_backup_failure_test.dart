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

  test('automatic backup write failure preserves prior bytes and retries safely',
      () async {
    final directory = await Directory.systemTemp.createTemp(
      'm03-auto-publication-failure-',
    );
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
    final timestamp = DateTime(2036, 6, 12, 3);
    final dailyDirectory = Directory(
      '${directory.path}${Platform.pathSeparator}Daily',
    );
    await dailyDirectory.create(recursive: true);
    final oldDaily = File(
      '${dailyDirectory.path}${Platform.pathSeparator}'
      'ventio_daily_2036_06_12.vtb',
    );
    const oldBytes = 'preserve-existing-recovery-bytes';
    await oldDaily.writeAsString(oldBytes, flush: true);
    final successBefore = LocalAutoBackupService.lastSuccessAt();
    var injectedWriteReached = false;
    LocalAutoBackupService.automaticBackupWriterForTesting = (file, bytes) async {
      injectedWriteReached = true;
      await file.writeAsBytes(
        bytes.take(bytes.length ~/ 2).toList(growable: false),
        flush: true,
      );
      throw FileSystemException('injected staged automatic-backup write failure');
    };
    try {
      await expectLater(
        LocalAutoBackupService.createBackupNow(
          fixture.store,
          settings: settings,
          reason: 'auto',
          now: timestamp,
        ),
        throwsA(isA<FileSystemException>()),
      );
    } finally {
      LocalAutoBackupService.automaticBackupWriterForTesting = null;
    }

    expect(injectedWriteReached, isTrue);
    expect(LocalAutoBackupService.lastSuccessAt(), successBefore);
    expect(await oldDaily.exists(), isFalse);
    final recoveryDirectory = Directory(
      '${directory.path}${Platform.pathSeparator}Recovery checkpoints',
    );
    final preserved = (await recoveryDirectory.list().toList())
        .whereType<File>()
        .where((file) => file.path.endsWith('.preserved'))
        .toList();
    expect(preserved, hasLength(1));
    expect(await preserved.single.readAsString(), oldBytes);
    expect(await oldDaily.exists(), isFalse);
    expect(await dailyDirectory.list().toList(), isEmpty,
        reason: 'failed staged bytes must not appear under the final daily path');

    final published = await LocalAutoBackupService.createBackupNow(
      fixture.store,
      settings: settings,
      reason: 'auto',
      now: timestamp,
    );
    expect(published.path, oldDaily.path);
    expect(await published.exists(), isTrue);
    expect(await published.length(), greaterThan(0));
    expect(LocalAutoBackupService.lastSuccessAt(), timestamp);
    expect(await preserved.single.readAsString(), oldBytes,
        reason: 'a verified retry must not remove the preserved prior artifact');

    var secondPublicationAttempted = false;
    LocalAutoBackupService.automaticBackupWriterForTesting = (file, bytes) async {
      secondPublicationAttempted = true;
      throw StateError('verified same-day backup should not be rewritten');
    };
    try {
      await LocalAutoBackupService.runDueBackup(fixture.store, now: timestamp);
    } finally {
      LocalAutoBackupService.automaticBackupWriterForTesting = null;
    }
    expect(secondPublicationAttempted, isFalse,
        reason: 'verified success metadata and archive should suppress same-day rewrite');
  });
}
