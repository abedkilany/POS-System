import 'package:archive/archive.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _grantBackupExport(M03Fixture fixture) =>
    fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'r12-sys028-actor',
        fullName: 'R12 SYS-028 actor',
        username: 'r12-sys028-actor',
        passwordHash: '',
        roleId: 'r12-sys028-role',
      ),
      currentRole: 'r12-sys028-role',
      permissions: {AppPermission.backupExport},
      rememberLogin: false,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Backup now reports metadata failure but preserves the complete encrypted artifact',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixture = (await tester.runAsync(M03Fixture.open))!;
      final backupRoot = await Directory.systemTemp.createTemp(
        'r12_sys028_backup_failure_',
      );
      addTearDown(() => backupRoot.delete(recursive: true));
      await _grantBackupExport(fixture);
      await LocalAutoBackupService.saveSettings(
        LocalAutoBackupSettings(
          enabled: false,
          locationPath: backupRoot.path,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 3,
        ),
      );

      const triggerName = 'r12_sys028_last_success_failure';
      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER $triggerName BEFORE INSERT ON settings
        WHEN NEW.key = 'local_auto_backup_last_success_v1'
        BEGIN SELECT RAISE(ABORT, 'r12 sys028 last-success fault'); END
      ''');
      try {
        await tester.pumpWidget(m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )));
        await tester.pumpAndSettle();
        var tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        await tester.tap(find.text(tr.text('settings_backups')));
        await tester.pumpAndSettle();
        tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        final header = find.text(tr.text('automatic_local_backup'));
        await tester.ensureVisible(header);
        await tester.tap(header);
        await tester.pumpAndSettle();

        final backupButton = find.widgetWithText(
          FilledButton,
          tr.text('backup_now'),
        );
        await tester.ensureVisible(backupButton);
        await tester.tap(backupButton);
        await tester.pumpAndSettle();

        final artifacts = Directory(
          '${backupRoot.path}${Platform.pathSeparator}Backup now',
        );
        expect(await artifacts.exists(), isTrue);
        final files = await artifacts.list(followLinks: false)
            .where((entry) => entry is File && entry.path.endsWith('.vtb'))
            .cast<File>().toList();
        expect(files, hasLength(1));
        final archive = ZipDecoder().decodeBytes(await files.single.readAsBytes());
        expect(archive.files.map((entry) => entry.name),
            containsAll(<String>['backup.json', 'manifest.json']));
        expect(await artifacts.list(followLinks: false)
            .where((entry) => entry.path.contains('.ventio-staging-')).length, 0);
        expect(LocalAutoBackupService.lastSuccessAt(), isNull);
        expect(
          LocalAutoBackupService.status.value.lastError,
          contains('r12 sys028 last-success fault'),
        );
        tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        final failurePrefix = tr.text('local_backup_failed').split('{').first;
        expect(find.textContaining(failurePrefix), findsOneWidget);
      } finally {
        await fixture.database.customStatement('DROP TRIGGER $triggerName');
      }
    },
  );
}
