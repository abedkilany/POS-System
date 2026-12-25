import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 concurrent Drive settings saves retain submitted field values',
    (tester) async {
      final secureValues = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureValues),
      ))!;
      const first = GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'M03-drive-concurrent-client-A',
        clientSecret: 'M03-drive-concurrent-secret-A',
        folderId: 'M03-drive-concurrent-folder-A',
        refreshToken: 'M03-drive-concurrent-refresh-A',
        accessToken: 'M03-drive-concurrent-access-A',
        accessTokenExpiresAt: null,
        dailyCount: 11,
        weeklyCount: 5,
        monthlyCount: 3,
      );
      const second = GoogleDriveBackupSettings(
        enabled: false,
        clientId: 'M03-drive-concurrent-client-B',
        clientSecret: 'M03-drive-concurrent-secret-B',
        folderId: 'M03-drive-concurrent-folder-B',
        refreshToken: 'M03-drive-concurrent-refresh-B',
        accessToken: 'M03-drive-concurrent-access-B',
        accessTokenExpiresAt: null,
        dailyCount: 17,
        weeklyCount: 8,
        monthlyCount: 4,
      );

      await Future.wait<void>([
        GoogleDriveBackupService.saveSettings(first),
        GoogleDriveBackupService.saveSettings(second),
      ]);

      final saved = await GoogleDriveBackupService.loadSettings();
      expect(saved.enabled, isIn(<bool>[first.enabled, second.enabled]));
      expect(saved.clientId, isIn(<String>[first.clientId, second.clientId]));
      expect(
        saved.clientSecret,
        isIn(<String>[first.clientSecret, second.clientSecret]),
      );
      expect(saved.folderId, isIn(<String>[first.folderId, second.folderId]));
      expect(
        saved.refreshToken,
        isIn(<String>[first.refreshToken, second.refreshToken]),
      );
      expect(
        saved.accessToken,
        isIn(<String>[first.accessToken, second.accessToken]),
      );
      expect(
        saved.dailyCount,
        isIn(<int>[first.dailyCount, second.dailyCount]),
      );
      expect(
        saved.weeklyCount,
        isIn(<int>[first.weeklyCount, second.weeklyCount]),
      );
      expect(
        saved.monthlyCount,
        isIn(<int>[first.monthlyCount, second.monthlyCount]),
      );

      final durableRows = await fixture.database.customSelect(
        'SELECT key, value FROM local_key_values WHERE key IN (?, ?, ?, ?, ?) '
        'ORDER BY key',
        variables: const <Variable<Object>>[
          Variable<String>('google_drive_backup_enabled_v1'),
          Variable<String>('google_drive_backup_client_id_v1'),
          Variable<String>('google_drive_backup_folder_id_v1'),
          Variable<String>('google_drive_backup_daily_count_v1'),
          Variable<String>('google_drive_backup_weekly_count_v1'),
        ],
      ).get();
      expect(durableRows, hasLength(5));
      final durable = <String, String>{
        for (final row in durableRows)
          row.read<String>('key'): row.read<String>('value'),
      };
      expect(durable['google_drive_backup_enabled_v1'],
          isIn(<String>['true', 'false']));
      expect(durable['google_drive_backup_client_id_v1'],
          isIn(<String>[first.clientId, second.clientId]));
      expect(durable['google_drive_backup_folder_id_v1'],
          isIn(<String>[first.folderId, second.folderId]));
    },
  );

  testWidgets(
    'M03 overlapping Drive settings saves expose their field write order',
    (tester) async {
      final secureValues = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureValues),
      ))!;
      addTearDown(fixture.close);
      final firstSecretReached = Completer<void>();
      final releaseFirstSave = Completer<void>();
      const storageChannel =
          MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storageChannel, (call) async {
        final arguments = call.arguments is Map
            ? call.arguments as Map<Object?, Object?>
            : const <Object?, Object?>{};
        final key = arguments['key'] as String? ?? '';
        switch (call.method) {
          case 'read':
            return secureValues[key];
          case 'write':
            final value = arguments['value'] as String? ?? '';
            if (key == 'google_drive_backup_client_secret_v1' &&
                value == 'M03-drive-overlap-secret-A') {
              if (!firstSecretReached.isCompleted) {
                firstSecretReached.complete();
              }
              await releaseFirstSave.future;
            }
            secureValues[key] = value;
            return null;
          case 'delete':
            secureValues.remove(key);
            return null;
          case 'deleteAll':
            secureValues.clear();
            return null;
          case 'containsKey':
            return secureValues.containsKey(key);
          case 'readAll':
            return Map<String, String>.of(secureValues);
        }
        return null;
      });

      const first = GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'M03-drive-overlap-client-A',
        clientSecret: 'M03-drive-overlap-secret-A',
        folderId: 'M03-drive-overlap-folder-A',
        refreshToken: 'M03-drive-overlap-refresh-A',
        accessToken: 'M03-drive-overlap-access-A',
        accessTokenExpiresAt: null,
        dailyCount: 11,
        weeklyCount: 5,
        monthlyCount: 3,
      );
      const second = GoogleDriveBackupSettings(
        enabled: false,
        clientId: 'M03-drive-overlap-client-B',
        clientSecret: 'M03-drive-overlap-secret-B',
        folderId: 'M03-drive-overlap-folder-B',
        refreshToken: 'M03-drive-overlap-refresh-B',
        accessToken: 'M03-drive-overlap-access-B',
        accessTokenExpiresAt: null,
        dailyCount: 17,
        weeklyCount: 8,
        monthlyCount: 4,
      );

      final firstSave = GoogleDriveBackupService.saveSettings(first);
      await firstSecretReached.future;
      try {
        await GoogleDriveBackupService.saveSettings(second);
      } finally {
        if (!releaseFirstSave.isCompleted) releaseFirstSave.complete();
      }
      await firstSave;

      final saved = await GoogleDriveBackupService.loadSettings();
      expect(saved.enabled, second.enabled);
      expect(saved.clientId, second.clientId);
      expect(saved.folderId, first.folderId);
      expect(saved.dailyCount, first.dailyCount);
      final durableRows = await fixture.database.customSelect(
        'SELECT key, value FROM local_key_values WHERE key IN (?, ?, ?, ?) '
        'ORDER BY key',
        variables: const <Variable<Object>>[
          Variable<String>('google_drive_backup_enabled_v1'),
          Variable<String>('google_drive_backup_client_id_v1'),
          Variable<String>('google_drive_backup_folder_id_v1'),
          Variable<String>('google_drive_backup_daily_count_v1'),
        ],
      ).get();
      final durable = <String, String>{
        for (final row in durableRows)
          row.read<String>('key'): row.read<String>('value'),
      };
      expect(durable['google_drive_backup_enabled_v1'], 'false');
      expect(durable['google_drive_backup_client_id_v1'], second.clientId);
      expect(durable['google_drive_backup_folder_id_v1'], first.folderId);
      expect(durable['google_drive_backup_daily_count_v1'], '11');
    },
  );
}
