import 'package:archive/archive.dart';
import 'dart:io';
import 'dart:convert';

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

  test('SYS-028.failure retained archive decrypts, earlier checkpoint survives and subsequent explicit backup succeeds', () async {
    final fixture = await M03Fixture.open();
    final root = await Directory.systemTemp.createTemp('r14-local-backup-');
    addTearDown(() => root.delete(recursive: true));
    await _grantBackupExport(fixture);
    final settings = LocalAutoBackupSettings(
      enabled: false, locationPath: root.path, dailyCount: 7,
      weeklyCount: 4, monthlyCount: 3,
    );
    await LocalAutoBackupService.saveSettings(settings);
    final key = fixture.store.runtime.identity.recoveryKey;
    expect(key.length, greaterThanOrEqualTo(8));
    Future<void> verifyArchive(File file) async {
      final bytes = await file.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      final manifest = jsonDecode(utf8.decode(
        archive.findFile('manifest.json')!.content as List<int>,
      )) as Map<String, dynamic>;
      expect(manifest['encrypted'], isTrue);
      expect(manifest['cipher'], 'aes-256-gcm');
      expect(manifest['keySource'], 'store-recovery-key');
      expect(manifest['reason'], 'manual');
      final encrypted = fixture.store.recovery.extractBackupJsonFromLocalBackupArchiveBytes(bytes);
      expect(fixture.store.recovery.isEncryptedBackupJson(encrypted), isTrue);
      final decrypted = fixture.store.recovery.decryptBackupJson(encrypted, key);
      expect(fixture.store.recovery.validateBackupJson(decrypted).isValid, isTrue);
    }
    final original = await LocalAutoBackupService.createBackupNow(fixture.store);
    await verifyArchive(original);
    final priorBytes = await original.readAsBytes();
    final priorSuccess = LocalAutoBackupService.lastSuccessAt();
    expect(priorSuccess, isNotNull);
    final folder = original.parent;
    await fixture.database.customStatement("""
      CREATE TEMP TRIGGER r14_local_backup_marker_fault BEFORE INSERT ON settings
      WHEN NEW.key = 'local_auto_backup_last_success_v1'
      BEGIN SELECT RAISE(ABORT, 'r14 local marker fault'); END
    """);
    File? retained;
    try {
      await expectLater(
        LocalAutoBackupService.createBackupNow(fixture.store),
        throwsA(predicate<Object>((error) => error.toString().contains('r14 local marker fault'))),
      );
      expect(LocalAutoBackupService.lastSuccessAt(), priorSuccess);
      expect(await original.readAsBytes(), priorBytes);
      final artifacts = folder.listSync().whereType<File>().where((f) => f.path.endsWith('.vtb')).toList();
      expect(artifacts, hasLength(2));
      retained = artifacts.singleWhere((file) => file.path != original.path);
      await verifyArchive(retained);
      expect(folder.listSync().where((file) => file.path.contains('.ventio-staging-')), isEmpty);
    } finally {
      await fixture.database.customStatement('DROP TRIGGER r14_local_backup_marker_fault');
    }
    final retainedFile = retained!;
    final retainedBytes = await retainedFile.readAsBytes();
    final retry = await LocalAutoBackupService.createBackupNow(fixture.store);
    await verifyArchive(retry);
    expect(await retainedFile.readAsBytes(), retainedBytes);
    expect(await original.readAsBytes(), priorBytes);
    expect(LocalAutoBackupService.lastSuccessAt(), isNotNull);
    expect(folder.listSync().whereType<File>().where((f) => f.path.endsWith('.vtb')), hasLength(3));
  });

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
