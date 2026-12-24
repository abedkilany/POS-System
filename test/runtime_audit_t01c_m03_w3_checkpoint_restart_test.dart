import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('M03 verified recovery checkpoint metadata survives database reopen', () async {
    final root = Directory.systemTemp.createTempSync('m03-checkpoint-restart-');
    addTearDown(() => root.deleteSync(recursive: true));
    final databaseFile = File('${root.path}${Platform.pathSeparator}store.sqlite');
    final checkpointDirectory = Directory(
      '${root.path}${Platform.pathSeparator}checkpoints',
    )..createSync(recursive: true);
    final original = await M03Fixture.open(file: databaseFile);
    await original.store.runtime.updateIdentityDuringSetup(
      original.store.runtime.identity.copyWith(
        recoveryKey: 'RK-M03-RESTART-CHECKPOINT',
      ),
    );
    await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
      enabled: true,
      locationPath: checkpointDirectory.path,
      dailyCount: 1,
      weeklyCount: 1,
      monthlyCount: 1,
    ));

    final created = await DisasterRecoveryService(original.store)
        .createVerifiedCheckpoint();
    expect(created.ok, isTrue);
    expect(File(created.path).existsSync(), isTrue);
    expect(File(created.path).lengthSync(), greaterThan(0));
    final checkpointAt =
        LocalDatabaseService.getString('phase10_last_recovery_checkpoint_v1');
    final verifiedAt = LocalDatabaseService.getString(
      'phase10_last_recovery_verification_v1',
    );
    final verifiedPath = LocalDatabaseService.getString(
      'phase10_last_recovery_verified_path_v1',
    );
    expect(checkpointAt, isNotNull);
    expect(verifiedAt, isNotNull);
    expect(verifiedPath, created.path);

    await original.store.runtime.prepareForShutdown();
    await LocalDatabaseService.resetForTesting();
    final reopened = await M03Fixture.open(file: databaseFile);
    expect(
      LocalDatabaseService.getString('phase10_last_recovery_checkpoint_v1'),
      checkpointAt,
    );
    expect(
      LocalDatabaseService.getString('phase10_last_recovery_verification_v1'),
      verifiedAt,
    );
    expect(
      LocalDatabaseService.getString('phase10_last_recovery_verified_path_v1'),
      created.path,
    );
    expect(File(created.path).existsSync(), isTrue);

    await reopened.store.runtime.prepareForShutdown();
  });
}
