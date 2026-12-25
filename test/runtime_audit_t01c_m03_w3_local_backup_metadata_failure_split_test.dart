import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 local backup metadata failure leaves the written artifact behind',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final root = Directory.systemTemp.createTempSync('m03-backup-failure-');
      addTearDown(() => root.deleteSync(recursive: true));
      final backupRoot = Directory('${root.path}${Platform.pathSeparator}backup');
      await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
        enabled: false,
        locationPath: backupRoot.path,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ));
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_fail_local_backup_success_metadata
        BEFORE INSERT ON settings
        WHEN NEW.key = 'local_auto_backup_last_success_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected local backup metadata failure');
        END;
      ''');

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
      final backups = manualDirectory.listSync().whereType<File>().toList();
      expect(backups, hasLength(1));
      final bytes = await tester.runAsync(backups.single.readAsBytes);
      expect(bytes, isNotEmpty);
      expect(bytes!.take(2), <int>[0x50, 0x4b]);
      expect(
        find.textContaining(tr.text('local_backup_failed')),
        findsOneWidget,
      );
      final lastSuccess = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('local_auto_backup_last_success_v1'),
        ],
      ).get();
      expect(lastSuccess, isEmpty);
    },
  );
}
