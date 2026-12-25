import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Object> _capture(Future<Object> operation) async {
  try {
    return await operation;
  } on Object catch (error) {
    return error;
  }
}

void main() {
  testWidgets(
    'M03 overlapping recovery checkpoint requests produce one artifact',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('m03-checkpoint-concurrent-');
      addTearDown(() => root.deleteSync(recursive: true));
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          recoveryKey: 'RK-M03-CHECKPOINT-CONCURRENT',
        ),
      );
      final checkpointDirectory = Directory(
        '${root.path}${Platform.pathSeparator}checkpoints',
      );
      await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
        enabled: true,
        locationPath: checkpointDirectory.path,
        dailyCount: 1,
        weeklyCount: 1,
        monthlyCount: 1,
      ));
      final service = DisasterRecoveryService(fixture.store);

      final firstOperation = _capture(service.createVerifiedCheckpoint());
      final secondOperation = _capture(service.createVerifiedCheckpoint());
      final results = await Future.wait<Object>([
        firstOperation,
        secondOperation,
      ]);

      final completed = results.whereType<DisasterRecoveryVerificationResult>();
      final rejected = results.whereType<StateError>();
      expect(completed, hasLength(1));
      expect(completed.single.ok, isTrue);
      expect(rejected, hasLength(1));
      final artifacts = checkpointDirectory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.vtb'))
          .toList(growable: false);
      expect(artifacts, hasLength(1));
      expect(artifacts.single.lengthSync(), greaterThan(0));
      final auditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'recovery_checkpoint_created'",
      ).getSingle();
      expect(auditCount.read<int>('row_count'), 1);
    },
  );
}
