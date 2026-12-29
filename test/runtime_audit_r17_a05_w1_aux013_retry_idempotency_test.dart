import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-013.retry_idempotency: replaying one checkpoint intent creates two verified artifacts and audit rows',
    () async {
      final fixture = await M03Fixture.open();
      final root = await Directory.systemTemp.createTemp(
        'r17_a05_aux013_checkpoint_replay_',
      );
      addTearDown(() => root.delete(recursive: true));
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w1-aux013-actor',
          fullName: 'R17 AUX-013 actor',
          username: 'r17-a05-w1-aux013-actor',
          passwordHash: '',
          roleId: 'r17-a05-w1-aux013-role',
        ),
        currentRole: 'r17-a05-w1-aux013-role',
        permissions: {
          AppPermission.maintenanceManage,
          AppPermission.backupExport,
        },
        rememberLogin: false,
      );
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          recoveryKey: 'RK-R17-A05-AUX013-REPLAY',
        ),
      );
      await LocalAutoBackupService.saveSettings(
        LocalAutoBackupSettings(
          enabled: false,
          locationPath: root.path,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 3,
        ),
      );
      final checkpointDirectory = Directory(
        '${root.path}${Platform.pathSeparator}Recovery checkpoints',
      );
      final service = DisasterRecoveryService(fixture.store);

      final first = await service.createVerifiedCheckpoint();
      final replay = await service.createVerifiedCheckpoint();

      final artifacts = await checkpointDirectory
          .list()
          .where((entity) => entity is File && entity.path.endsWith('.vtb'))
          .cast<File>()
          .toList();
      expect(first.ok, isTrue);
      expect(replay.ok, isTrue);
      expect(first.path, isNot(replay.path));
      expect(
        artifacts.map((file) => file.path).toSet(),
        <String>{first.path, replay.path},
      );
      expect(await artifacts[0].length(), greaterThan(0));
      expect(await artifacts[1].length(), greaterThan(0));

      final auditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'recovery_checkpoint_created'",
      ).getSingle();
      expect(auditCount.read<int>('row_count'), 2);
    },
  );
}
