import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 manual local backup passes the recovery verifier',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final directory = Directory.systemTemp.createTempSync('m03-backup-consumer-');
      addTearDown(() => directory.deleteSync(recursive: true));
      await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
        enabled: true,
        locationPath: directory.path,
        dailyCount: 1,
        weeklyCount: 1,
        monthlyCount: 1,
      ));
      await tester.pumpWidget(m03App(SettingsPage(
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
        store: fixture.store,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      );
      await tester.tap(find.text(tr.text('settings_backups')).last);
      await tester.pumpAndSettle();
      final backup = find.widgetWithText(
        FilledButton,
        tr.text('backup_now'),
      ).first;
      final file = await tester.runAsync(() async {
        await tester.tap(backup);
        final timer = Stopwatch()..start();
        while (timer.elapsed < const Duration(seconds: 10)) {
          final files = directory
              .listSync(recursive: true)
              .whereType<File>()
              .where((item) => item.path.endsWith('.vtb'))
              .toList();
          if (files.isNotEmpty) return files.single;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        throw StateError('The manual backup did not create a .vtb file.');
      });
      await tester.pumpAndSettle();

      final verification =
          await DisasterRecoveryService(fixture.store).verifyLatestBackup();
      expect(verification.ok, isTrue);
      expect(verification.path, file!.path);
      expect(File(verification.path).existsSync(), isTrue);
      expect(verification.backupVersion, greaterThan(0));
    },
  );
}
