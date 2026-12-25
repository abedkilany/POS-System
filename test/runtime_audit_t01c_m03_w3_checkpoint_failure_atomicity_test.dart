import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 failed checkpoint write leaves no verification metadata or artifact',
    (tester) async {
      m03UseWideView(tester);
      final root =
          await Directory.systemTemp.createTemp('m03-checkpoint-failure-');
      addTearDown(() => root.delete(recursive: true));
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: File('${root.path}/store.sqlite'),
        ),
      ))!;
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          recoveryKey: 'RK-M03-CHECKPOINT-FAILURE',
        ),
      );
      final blockedPath = File('${root.path}/not-a-directory')
        ..writeAsStringSync('blocks checkpoint directory creation');
      await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
        enabled: true,
        locationPath: blockedPath.path,
        dailyCount: 1,
        weeklyCount: 1,
        monthlyCount: 1,
      ));

      await tester.pumpWidget(
        m03App(MaintenancePage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(MaintenancePage)),
      );
      final create = find.widgetWithText(
        FilledButton,
        tr.text('create_recovery_checkpoint'),
      );
      await tester.ensureVisible(create);
      await tester.tap(create);
      await tester.pumpAndSettle();

      expect(
        LocalDatabaseService.getString('phase10_last_recovery_checkpoint_v1'),
        isNull,
      );
      expect(
        LocalDatabaseService.getString('phase10_last_recovery_verification_v1'),
        isNull,
      );
      expect(
        LocalDatabaseService.getString('phase10_last_recovery_verified_path_v1'),
        isNull,
      );
      expect(Directory('${blockedPath.path}/Recovery checkpoints').existsSync(),
          isFalse);
      expect(find.textContaining(tr.text('recovery_checkpoint_failed')),
          findsOneWidget);
    },
  );
}
