import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 MaintenancePage checkpoint is accepted by recovery verification',
    (tester) async {
      m03UseWideView(tester);
      final directory =
          await Directory.systemTemp.createTemp('m03-checkpoint-ui-');
      addTearDown(() => directory.delete(recursive: true));
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: File('${directory.path}/store.sqlite'),
        ),
      ))!;
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          recoveryKey: 'RK-M03-UI-CHECKPOINT',
        ),
      );
      final checkpointDirectory = Directory(
        '${directory.path}${Platform.pathSeparator}checkpoints',
      )..createSync(recursive: true);
      await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
        enabled: true,
        locationPath: checkpointDirectory.path,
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

      final files = checkpointDirectory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.vtb'))
          .toList();
      expect(files, hasLength(1));
      expect(files.single.lengthSync(), greaterThan(0));
      final verification =
          await DisasterRecoveryService(fixture.store).verifyLatestBackup();
      expect(verification.ok, isTrue);
      expect(verification.path, files.single.path);
      expect(verification.backupVersion, greaterThan(0));
    },
  );
}
