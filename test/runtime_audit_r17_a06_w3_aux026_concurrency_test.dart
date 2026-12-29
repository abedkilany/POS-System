import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'overlapping due local backups produce one inspectable encrypted daily artifact',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('audit-r17-a06-aux026-');
      final databaseFile = File('${directory.path}/startup-backup.sqlite');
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
      final dueAt = DateTime(2026, 1, 20, 3);

      await Future.wait<void>(<Future<void>>[
        LocalAutoBackupService.runDueBackup(fixture.store, now: dueAt),
        LocalAutoBackupService.runDueBackup(fixture.store, now: dueAt),
      ]);

      final dailyDirectory =
          Directory('${backupRoot.path}${Platform.pathSeparator}Daily');
      final dailyArtifacts = await dailyDirectory
          .list(followLinks: false)
          .where((entity) =>
              entity is File && entity.path.toLowerCase().endsWith('.vtb'))
          .toList();
      expect(dailyArtifacts, hasLength(1));
      final artifact = dailyArtifacts.single as File;
      final bytes = await artifact.readAsBytes();
      expect(bytes, isNotEmpty);
      final archive = ZipDecoder().decodeBytes(bytes);
      expect(
        archive.files.map((entry) => entry.name),
        containsAll(<String>['backup.json', 'manifest.json']),
      );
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
      expect(LocalAutoBackupService.lastSuccessAt(), isNotNull);
    },
  );
}
