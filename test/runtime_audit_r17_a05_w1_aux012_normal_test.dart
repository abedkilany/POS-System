import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-012.normal: due host backup writes a readable encrypted archive and success marker',
    () async {
      final fixture = await M03Fixture.open();
      final directory = await Directory.systemTemp.createTemp(
        'r17_a05_aux012_normal_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final settings = LocalAutoBackupSettings(
        enabled: true,
        locationPath: directory.path,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w1-aux012-actor',
          fullName: 'R17 AUX-012 actor',
          username: 'r17-a05-w1-aux012-actor',
          passwordHash: '',
          roleId: 'r17-a05-w1-aux012-role',
        ),
        currentRole: 'r17-a05-w1-aux012-role',
        permissions: {AppPermission.backupExport},
        rememberLogin: false,
      );
      await LocalAutoBackupService.saveSettings(settings);

      final dueAt = DateTime(2026, 1, 20, 2, 15);
      final actorId = fixture.store.security.activeUser?.id;
      final storeId = fixture.store.runtime.identity.storeId;
      expect(actorId, isNotNull);
      expect(storeId, isNotEmpty);

      await LocalAutoBackupService.runDueBackup(
        fixture.store,
        now: DateTime(2026, 1, 20, 1, 59),
      );
      expect(await Directory('${directory.path}${Platform.pathSeparator}Daily').exists(), isFalse);
      expect(LocalAutoBackupService.lastSuccessAt(), isNull);

      await LocalAutoBackupService.runDueBackup(fixture.store, now: dueAt);

      final dailyDirectory = Directory(
        '${directory.path}${Platform.pathSeparator}Daily',
      );
      final dailyFiles = await dailyDirectory
          .list()
          .where((entity) => entity is File && entity.path.endsWith('.vtb'))
          .cast<File>()
          .toList();
      expect(dailyFiles, hasLength(1));
      expect(
        dailyFiles.single.uri.pathSegments.last,
        'ventio_daily_2026_01_20.vtb',
      );
      final bytes = await dailyFiles.single.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      final manifestFile = archive.findFile('manifest.json');
      expect(manifestFile, isNotNull);
      final manifest = jsonDecode(
        utf8.decode(manifestFile!.content as List<int>),
      ) as Map<String, dynamic>;
      expect(manifest['type'], 'local-auto-backup');
      expect(manifest['reason'], 'auto');
      expect(manifest['generatedAt'], dueAt.toIso8601String());
      expect(manifest['encrypted'], isTrue);
      expect(manifest['cipher'], 'aes-256-gcm');
      final encrypted = fixture.store.recovery
          .extractBackupJsonFromLocalBackupArchiveBytes(bytes);
      expect(fixture.store.recovery.isEncryptedBackupJson(encrypted), isTrue);
      final decrypted = fixture.store.recovery.decryptBackupJson(
        encrypted,
        fixture.store.runtime.identity.recoveryKey,
      );
      expect(fixture.store.recovery.validateBackupJson(decrypted).isValid, isTrue);

      final successAt = LocalAutoBackupService.lastSuccessAt();
      expect(successAt, dueAt);
      final durableSuccess = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[
          Variable<String>('local_auto_backup_last_success_v1'),
        ],
      ).getSingle();
      expect(durableSuccess.data['value'], dueAt.toIso8601String());
      expect(fixture.store.security.activeUser?.id, actorId);
      expect(fixture.store.runtime.identity.storeId, storeId);
    },
  );
}
