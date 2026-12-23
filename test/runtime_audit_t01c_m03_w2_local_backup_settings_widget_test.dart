import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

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

  testWidgets('client cannot access automatic local backup or create its files',
      (tester) async {
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(role: DeviceRole.client),
    ))!;
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('m03-client-backup-'),
    ))!;
    addTearDown(() => directory.delete(recursive: true));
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
    expect(find.text('Automatic local backup'), findsNothing);

    await expectLater(
      tester.runAsync(
        () => LocalAutoBackupService.createBackupNow(
          fixture.store,
          settings: LocalAutoBackupSettings(
            enabled: true,
            locationPath: directory.path,
            dailyCount: 7,
            weeklyCount: 4,
            monthlyCount: 3,
          ),
          reason: 'manual',
        ),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Local backup is only available on the Host device.',
        ),
      ),
    );
    expect(directory.listSync(), isEmpty);
  });

  testWidgets('role without backup scope cannot open the Settings Backups section',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    const viewerPermissions = <String>{AppPermission.settingsView};
    await tester.runAsync(() => fixture.store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm03-backup-restricted-user',
            fullName: 'M03 Backup Restricted',
            username: 'm03_backup_restricted',
            passwordHash: '',
            roleId: 'm03-settings-view-only',
            extraPermissions: viewerPermissions,
          ),
          currentRole: 'M03 settings view only',
          permissions: viewerPermissions,
          rememberLogin: false,
        ));
    expect(fixture.store.security.hasPermission(AppPermission.settingsView), isTrue);
    expect(fixture.store.security.hasPermission(AppPermission.backupExport), isFalse);
    expect(fixture.store.security.hasPermission(AppPermission.backupRestore), isFalse);
    expect(fixture.store.security.hasPermission(AppPermission.backupManage), isFalse);
    expect(fixture.store.security.hasPermission(AppPermission.settingsManage), isFalse);
    expect(fixture.store.security.hasPermission(AppPermission.syncManage), isFalse);

    m03UseWideView(tester);
    await tester.pumpWidget(m03App(SettingsPage(
      onLocaleChanged: (_) {},
      onThemeModeChanged: (_) {},
      themeMode: ThemeMode.light,
      store: fixture.store,
    )));
    await tester.pumpAndSettle();

    final settingsPage = tester.element(find.byType(SettingsPage));
    final generalLabel = AppLocalizations.of(settingsPage).text('settings_general');
    expect(find.text(generalLabel), findsOneWidget);
    expect(find.text('Backups'), findsNothing);
    expect(find.text('Automatic local backup'), findsNothing);
  });
}
