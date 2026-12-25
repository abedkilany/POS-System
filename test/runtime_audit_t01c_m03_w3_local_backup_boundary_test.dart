import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 Settings manual backup reports a file used as its destination folder',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final directory = Directory.systemTemp.createTempSync('m03-backup-boundary-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final blockedPath = File('${directory.path}/not-a-folder');
      blockedPath.writeAsStringSync('preserve this fixture file');
      await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
        enabled: true,
        locationPath: blockedPath.path,
        dailyCount: 1,
        weeklyCount: 1,
        monthlyCount: 1,
      ));
      final lastSuccessBefore = LocalAutoBackupService.lastSuccessAt();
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
      await tester.tap(backup);
      await tester.pumpAndSettle();

      expect(find.textContaining('Local backup failed'), findsOneWidget);
      expect(blockedPath.readAsStringSync(), 'preserve this fixture file');
      expect(directory.listSync(), hasLength(1));
      expect(LocalAutoBackupService.lastSuccessAt(), lastSuccessBefore);
    },
  );
}
