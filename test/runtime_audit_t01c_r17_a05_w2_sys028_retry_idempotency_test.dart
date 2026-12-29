import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R17-A05-W2-SYS028-RETRY-01 replays a manual backup intent after archive write ambiguity',
    () async {
      final fixture = await M03Fixture.open();
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-sys028-actor',
          fullName: 'R17 SYS-028 actor',
          username: 'r17-sys028-actor',
          passwordHash: '',
          roleId: 'r17-sys028-role',
        ),
        currentRole: 'r17-sys028-role',
        permissions: {AppPermission.backupExport},
        rememberLogin: false,
      );
      final root = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys028-retry-',
      );
      addTearDown(() => root.delete(recursive: true));

      const settings = LocalAutoBackupSettings(
        enabled: true,
        locationPath: '',
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      );
      final configured = settings.copyWith(locationPath: root.path);
      final fixedTime = DateTime.utc(2026, 2, 7, 8, 9, 10);
      final operationId =
          await LocalAutoBackupService.prepareManualBackupOperationId();
      expect(operationId, isNotEmpty);
      expect(
        LocalDatabaseService.getString(
            'local_auto_backup_manual_operation_v1'),
        operationId,
      );

      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER r17_sys028_manual_marker_fault BEFORE INSERT ON settings
        WHEN NEW.key = 'local_auto_backup_last_success_v1'
        BEGIN SELECT RAISE(ABORT, 'r17 sys028 ambiguous success marker fault'); END
      ''');
      try {
        await expectLater(
          LocalAutoBackupService.createBackupNow(
            fixture.store,
            settings: configured,
            reason: 'manual',
            operationId: operationId,
            now: fixedTime,
          ),
          throwsA(predicate<Object>((error) => error
              .toString()
              .contains('r17 sys028 ambiguous success marker fault'))),
        );
      } finally {
        await fixture.database
            .customStatement('DROP TRIGGER r17_sys028_manual_marker_fault');
      }

      final manualDirectory = Directory(
          '${root.path}${Platform.pathSeparator}Backup now');
      final afterAmbiguousFailure = await manualDirectory
          .list(followLinks: false)
          .where((item) => item is File && item.path.endsWith('.vtb'))
          .cast<File>()
          .toList();
      expect(afterAmbiguousFailure, hasLength(1));
      final retained = afterAmbiguousFailure.single;
      final retainedBytes = await retained.readAsBytes();
      final archive = ZipDecoder().decodeBytes(retainedBytes);
      final manifest = jsonDecode(utf8.decode(
        archive.findFile('manifest.json')!.content as List<int>,
      )) as Map<String, dynamic>;
      expect(manifest['operationId'], operationId);
      expect(manifest['reason'], 'manual');
      expect(manifest['encrypted'], isTrue);
      expect(archive.findFile('backup.json'), isNotNull);
      final encrypted = fixture.store.recovery
          .extractBackupJsonFromLocalBackupArchiveBytes(retainedBytes);
      expect(fixture.store.recovery.isEncryptedBackupJson(encrypted), isTrue);
      final decrypted = fixture.store.recovery.decryptBackupJson(
          encrypted, fixture.store.runtime.identity.recoveryKey);
      expect(
          fixture.store.recovery.validateBackupJson(decrypted).isValid, isTrue);
      expect(LocalAutoBackupService.lastSuccessAt(), isNull);
      expect(
        LocalDatabaseService.getString(
            'local_auto_backup_manual_operation_v1'),
        operationId,
      );
      final retriedOperationId =
          await LocalAutoBackupService.prepareManualBackupOperationId();
      expect(retriedOperationId, operationId);

      final replay = await LocalAutoBackupService.createBackupNow(
        fixture.store,
        settings: configured,
        reason: 'manual',
        operationId: retriedOperationId,
        now: fixedTime,
      );
      final afterReplay = await manualDirectory
          .list(followLinks: false)
          .where((item) => item is File && item.path.endsWith('.vtb'))
          .cast<File>()
          .toList();
      expect(replay.path, retained.path);
      expect(await retained.readAsBytes(), retainedBytes);
      expect(afterReplay, hasLength(1));
      expect(LocalAutoBackupService.lastSuccessAt(), fixedTime);
      expect(
        LocalDatabaseService.getString(
            'local_auto_backup_manual_operation_v1'),
        '',
      );
      final nextIntentId =
          await LocalAutoBackupService.prepareManualBackupOperationId();
      expect(nextIntentId, isNot(operationId));
    },
  );
}
