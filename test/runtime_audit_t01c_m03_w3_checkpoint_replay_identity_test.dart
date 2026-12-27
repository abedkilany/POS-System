import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 replaying a completed checkpoint request creates another artifact',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('m03-checkpoint-replay-');
      addTearDown(() => root.deleteSync(recursive: true));
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          recoveryKey: 'RK-M03-CHECKPOINT-REPLAY',
        ),
      );
      final checkpointDirectory = Directory(
        '${root.path}${Platform.pathSeparator}checkpoints',
      );
      await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
        enabled: true,
        locationPath: checkpointDirectory.path,
        dailyCount: 2,
        weeklyCount: 2,
        monthlyCount: 2,
      ));
      final service = DisasterRecoveryService(fixture.store);

      final first = await service.createVerifiedCheckpoint();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      final replay = await service.createVerifiedCheckpoint();

      final artifacts = checkpointDirectory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.vtb'))
          .toList(growable: false);
      expect(first.ok, isTrue);
      expect(replay.ok, isTrue);
      expect(first.path, isNot(replay.path));
      expect(artifacts.map((file) => file.path).toSet(),
          <String>{first.path, replay.path});
      expect(artifacts.every((file) => file.lengthSync() > 0), isTrue);
      final auditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'recovery_checkpoint_created'",
      ).getSingle();
      expect(auditCount.read<int>('row_count'), 2);
    },
  );
}
