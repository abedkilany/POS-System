import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 replaying Settings Backup Now creates a second manual artifact',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final root = Directory.systemTemp.createTempSync('m03-backup-replay-');
      addTearDown(() => root.deleteSync(recursive: true));
      final backupRoot = Directory('${root.path}${Platform.pathSeparator}backup');
      await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
        enabled: false,
        locationPath: backupRoot.path,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ));

      await tester.pumpWidget(
        m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_backups')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('automatic_local_backup')));
      await tester.pumpAndSettle();

      await tester.tap(find.text(tr.text('backup_now')));
      await tester.pumpAndSettle();
      final manualDirectory =
          Directory('${backupRoot.path}${Platform.pathSeparator}Backup now');
      final firstArtifacts =
          manualDirectory.listSync().whereType<File>().toList();
      expect(firstArtifacts, hasLength(1));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );

      await tester.tap(find.text(tr.text('backup_now')));
      await tester.pumpAndSettle();

      final replayArtifacts =
          manualDirectory.listSync().whereType<File>().toList();
      expect(replayArtifacts, hasLength(2));
      expect(
        replayArtifacts.map((file) => file.path).toSet().length,
        2,
      );
      expect(replayArtifacts.every((file) => file.lengthSync() > 0), isTrue);
    },
  );
}
