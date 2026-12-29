import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'automatic backup metadata failure preserves prior checkpoint and complete archive',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('audit-r17-a06-aux026-fail-');
      final databaseFile = File('${directory.path}/startup-backup-failure.sqlite');
      final fixture = await M03Fixture.open(file: databaseFile);
      addTearDown(() async {
        await fixture.close();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      final backupRoot = Directory('${directory.path}/automatic-backups');
      await LocalAutoBackupService.saveSettings(
        LocalAutoBackupSettings(
          enabled: true,
          locationPath: backupRoot.path,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 3,
        ),
      );
      final priorSuccess = DateTime.utc(2025, 12, 31, 23, 59);
      await LocalDatabaseService.setString(
        'local_auto_backup_last_success_v1',
        priorSuccess.toIso8601String(),
      );
      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER r17_local_backup_marker_fault
        BEFORE INSERT ON settings
        WHEN NEW.key = 'local_auto_backup_last_success_v1'
        BEGIN SELECT RAISE(ABORT, 'r17 local backup marker fault'); END
      ''');

      try {
        await expectLater(
          LocalAutoBackupService.runDueBackup(
            fixture.store,
            now: DateTime(2026, 1, 20, 3),
          ),
          throwsA(
            predicate<Object>(
              (error) => error.toString().contains('r17 local backup marker fault'),
            ),
          ),
        );

        expect(LocalAutoBackupService.lastSuccessAt(), priorSuccess);
        final persistedCheckpoint = await fixture.database.customSelect(
          "SELECT value FROM settings WHERE key = 'local_auto_backup_last_success_v1'",
        ).getSingle();
        expect(
          DateTime.parse(persistedCheckpoint.read<String>('value')),
          priorSuccess,
        );
        final dailyDirectory =
            Directory('${backupRoot.path}${Platform.pathSeparator}Daily');
        final artifacts = await dailyDirectory
            .list(followLinks: false)
            .where((entity) =>
                entity is File && entity.path.toLowerCase().endsWith('.vtb'))
            .cast<File>()
            .toList();
        expect(artifacts, hasLength(1));
        final bytes = await artifacts.single.readAsBytes();
        expect(bytes, isNotEmpty);
        final archive = ZipDecoder().decodeBytes(bytes);
        final manifest = jsonDecode(
          utf8.decode(archive.findFile('manifest.json')!.content as List<int>),
        ) as Map<String, dynamic>;
        expect(manifest['reason'], 'auto');
        expect(manifest['encrypted'], isTrue);
        final encrypted = fixture.store.recovery
            .extractBackupJsonFromLocalBackupArchiveBytes(bytes);
        expect(fixture.store.recovery.isEncryptedBackupJson(encrypted), isTrue);
        final decrypted = fixture.store.recovery.decryptBackupJson(
          encrypted,
          fixture.store.runtime.identity.recoveryKey,
        );
        expect(fixture.store.recovery.validateBackupJson(decrypted).isValid, isTrue);
        for (final category in <String>['Weekly', 'Monthly']) {
          final categoryDirectory = Directory(
            '${backupRoot.path}${Platform.pathSeparator}$category',
          );
          final categoryArtifacts = await categoryDirectory
              .list(followLinks: false)
              .where((entity) =>
                  entity is File && entity.path.toLowerCase().endsWith('.vtb'))
              .toList();
          expect(categoryArtifacts, hasLength(1));
        }
        expect(
          await dailyDirectory
              .list(followLinks: false)
              .where((entity) => entity.path.contains('.ventio-staging-'))
              .length,
          0,
        );
        expect(
          LocalAutoBackupService.status.value.lastError,
          contains('r17 local backup marker fault'),
        );
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER r17_local_backup_marker_fault',
        );
      }
    },
  );
}
