import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Settings backup control saves retention into local SQLite',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await tester.runAsync(() => LocalAutoBackupService.saveSettings(
          const LocalAutoBackupSettings(
            enabled: true,
            locationPath: '/m03-fixture/local-backups',
            dailyCount: 7,
            weeklyCount: 4,
            monthlyCount: 3,
          ),
        ));
    m03UseWideView(tester);
    await tester.pumpWidget(m03App(SettingsPage(
      onLocaleChanged: (_) {},
      onThemeModeChanged: (_) {},
      themeMode: ThemeMode.light,
      store: fixture.store,
    )));
    await tester.pumpAndSettle();

    final backups = find.text('Backups');
    expect(backups, findsOneWidget);
    await tester.tap(backups);
    await tester.pumpAndSettle();
    expect(find.text('Backup & Restore'), findsOneWidget);
    final autoBackup = find.text('Automatic local backup');
    expect(autoBackup, findsOneWidget);
    await tester.tap(autoBackup);
    await tester.pumpAndSettle();

    final dailyCopies = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == 'Daily copies',
    );
    expect(dailyCopies, findsOneWidget);
    await tester.enterText(dailyCopies, '13');
    await tester.pumpAndSettle();
    final save = find.widgetWithText(OutlinedButton, 'Save backup settings');
    expect(save, findsOneWidget);
    await tester.ensureVisible(save);
    final persisted = await tester.runAsync(() async {
      await tester.tap(save);
      final deadline = Stopwatch()..start();
      while (deadline.elapsed < const Duration(seconds: 2)) {
        final row = await fixture.database.customSelect('''
          SELECT value FROM settings
           WHERE key = 'local_auto_backup_daily_count_v1'
        ''').getSingleOrNull();
        if (row?.read<String>('value') == '13') return row;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      throw StateError('Local backup settings write did not reach SQLite.');
    });
    await tester.pumpAndSettle();
    expect(persisted?.read<String>('value'), '13');
    expect(find.text('Local backup settings saved.'), findsOneWidget);
  });
}
