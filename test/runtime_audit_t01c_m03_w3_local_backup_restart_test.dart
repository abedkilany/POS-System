import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 manual backup remains verifiable after reopening the local database',
    (tester) async {
      m03UseWideView(tester);
      final root = Directory.systemTemp.createTempSync('m03-backup-restart-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}${Platform.pathSeparator}store.sqlite');
      final backupDirectory = Directory('${root.path}${Platform.pathSeparator}backups')
        ..createSync(recursive: true);
      final original = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
        enabled: true,
        locationPath: backupDirectory.path,
        dailyCount: 1,
        weeklyCount: 1,
        monthlyCount: 1,
      ));
      await tester.pumpWidget(m03App(SettingsPage(
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
        store: original.store,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      );
      await tester.tap(find.text(tr.text('settings_backups')).last);
      await tester.pumpAndSettle();
      final backupButton = find.widgetWithText(
        FilledButton,
        tr.text('backup_now'),
      ).first;
      final backup = await tester.runAsync(() async {
        await tester.tap(backupButton);
        final timer = Stopwatch()..start();
        while (timer.elapsed < const Duration(seconds: 10)) {
          final files = backupDirectory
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

      await original.store.runtime.prepareForShutdown();
      await LocalDatabaseService.resetForTesting();
      final reopened = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      final verification = await tester.runAsync(
        () => DisasterRecoveryService(reopened.store).verifyLatestBackup(),
      );

      expect(backup, isNotNull);
      expect(verification!.ok, isTrue);
      expect(verification.path, backup!.path);
      expect(File(verification.path).existsSync(), isTrue);
      expect(verification.backupVersion, greaterThan(0));
    },
  );
}
