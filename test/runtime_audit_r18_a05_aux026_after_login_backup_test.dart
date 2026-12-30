import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/startup_timing_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<String?> _readBackupMarker(M03Fixture fixture, String table) async {
  final tableName = switch (table) {
    'settings' => 'settings',
    'local_key_values' => 'local_key_values',
    _ => throw ArgumentError.value(table, 'table'),
  };
  final rows = await fixture.database.customSelect(
    'SELECT value FROM $tableName '
    "WHERE key = 'local_auto_backup_last_success_v1'",
  ).get();
  return rows.isEmpty ? null : rows.single.read<String>('value');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUX-026: authenticated due callback reuses its verified artifact after marker-write recovery',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-a05-aux026-'),
      ))!;
      final secureStorageValues = <String, String>{};
      final databaseFile = File('${directory.path}/retry.sqlite');
      final root = Directory('${directory.path}/backups');
      final dueAt = DateTime(2026, 2, 12, 3);
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureStorageValues,
        ),
      ))!;
      final priorBackupAttemptCount = StartupTimingService.snapshot()
          .where((record) =>
              record.label == 'ventio_app.run_local_backup_after_login')
          .length;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
        await tester.runAsync(() async {
          if (await directory.exists()) await directory.delete(recursive: true);
        });
      });
      await tester.runAsync(
        () => LocalAutoBackupService.saveSettings(
          LocalAutoBackupSettings(
            enabled: true,
            locationPath: root.path,
            dailyCount: 7,
            weeklyCount: 4,
            monthlyCount: 3,
          ),
        ),
      );
      expect(
        await tester.runAsync(() => _readBackupMarker(fixture, 'settings')),
        isNull,
      );
      expect(
        await tester.runAsync(
          () => _readBackupMarker(fixture, 'local_key_values'),
        ),
        isNull,
      );
      await tester.runAsync(
        () => fixture.database.customStatement('''
          CREATE TRIGGER fail_a05_daily_marker
          BEFORE INSERT ON settings
          WHEN NEW.key = 'local_auto_backup_last_success_v1'
          BEGIN SELECT RAISE(ABORT, 'fixture marker failure'); END;
        '''),
      );

      var overlapStarted = false;
      Future<void>? overlap;
      void overlapDueBackup() {
        if (overlapStarted || !LocalAutoBackupService.status.value.isRunning) {
          return;
        }
        overlapStarted = true;
        // The mounted after-login callback owns the first invocation. Enter a
        // second valid due request while its write is in progress; the service
        // must coalesce it instead of producing another daily artifact.
        overlap = LocalAutoBackupService.runDueBackup(
          fixture.store,
          now: dueAt,
        );
      }

      LocalAutoBackupService.status.addListener(overlapDueBackup);
      addTearDown(() =>
          LocalAutoBackupService.status.removeListener(overlapDueBackup));

      Future<void> mountAndAdvance() async {
        await tester.pumpWidget(VentioApp(
          store: fixture.store,
          afterLoginDelay: const Duration(milliseconds: 500),
          backupDelay: Duration.zero,
          backupNow: dueAt,
        ));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
      }

      Future<void> waitForBackupAttemptCount(int count) async {
        for (var attempt = 0; attempt < 500; attempt++) {
          final observed = StartupTimingService.snapshot()
              .where((record) =>
                  record.label == 'ventio_app.run_local_backup_after_login')
              .length;
          if (observed >= count) {
            expect(observed, count);
            return;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 10));
        }
        throw StateError('After-login backup callback did not complete.');
      }

      await mountAndAdvance();
      await waitForBackupAttemptCount(priorBackupAttemptCount + 1);
      final failedAttempt = StartupTimingService.snapshot().lastWhere(
        (record) => record.label == 'ventio_app.run_local_backup_after_login',
      );
      expect(failedAttempt.failed, isTrue);
      expect(failedAttempt.details, contains('fixture marker failure'));
      await tester.pump(const Duration(seconds: 5));
      LocalAutoBackupService.status.removeListener(overlapDueBackup);
      await overlap;
      expect(overlapStarted, isTrue);
      final artifact = File(
        '${root.path}${Platform.pathSeparator}Daily${Platform.pathSeparator}'
        'ventio_daily_2026_02_12.vtb',
      );
      expect(await tester.runAsync(artifact.exists), isTrue);
      expect(LocalAutoBackupService.lastSuccessAt(), isNull);
      expect(
        await tester.runAsync(() => _readBackupMarker(fixture, 'settings')),
        isNull,
      );
      expect(
        await tester.runAsync(
          () => _readBackupMarker(fixture, 'local_key_values'),
        ),
        isNull,
      );
      final firstBytes = (await tester.runAsync(artifact.readAsBytes))!;
      final firstArchive = ZipDecoder().decodeBytes(firstBytes, verify: true);
      final encrypted = fixture.store.recovery
          .extractBackupJsonFromLocalBackupArchiveBytes(firstBytes);
      final clear = fixture.store.recovery.decryptBackupJson(
        encrypted,
        fixture.store.runtime.identity.recoveryKey,
      );
      expect(fixture.store.recovery.validateBackupJson(clear).isValid, isTrue);
      expect(
        jsonDecode(utf8.decode(
          firstArchive.findFile('manifest.json')!.content as List<int>,
        )),
        isA<Map<String, dynamic>>(),
      );

      await tester.runAsync(
        () => fixture.database.customStatement(
          'DROP TRIGGER fail_a05_daily_marker',
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureStorageValues,
        ),
      ))!;
      await mountAndAdvance();
      await waitForBackupAttemptCount(priorBackupAttemptCount + 2);
      final repairedAttempt = StartupTimingService.snapshot().lastWhere(
        (record) => record.label == 'ventio_app.run_local_backup_after_login',
      );
      expect(repairedAttempt.failed, isFalse);
      await tester.pump(const Duration(seconds: 5));

      expect(LocalAutoBackupService.lastSuccessAt(), dueAt);
      expect(
        await tester.runAsync(() => _readBackupMarker(fixture, 'settings')),
        dueAt.toIso8601String(),
      );
      expect(
        await tester.runAsync(
          () => _readBackupMarker(fixture, 'local_key_values'),
        ),
        dueAt.toIso8601String(),
      );
      expect(await tester.runAsync(artifact.readAsBytes), firstBytes);
      expect(
        await tester.runAsync(() =>
            Directory('${root.path}${Platform.pathSeparator}Daily')
                .list(followLinks: false)
                .where((entry) => entry is File && entry.path.endsWith('.vtb'))
                .length),
        1,
      );
    },
  );

  testWidgets(
    'AUX-026: authenticated after-login callback runs for an ineligible disabled backup without creating an archive',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-a05-aux026-ineligible-'),
      ))!;
      final root = Directory('${directory.path}/must-not-be-created');
      final fixture = (await tester.runAsync(M03Fixture.open))!;
      final before = StartupTimingService.snapshot()
          .where((record) =>
              record.label == 'ventio_app.run_local_backup_after_login')
          .length;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
        await tester.runAsync(() async {
          if (await directory.exists()) await directory.delete(recursive: true);
        });
      });
      await tester.runAsync(
        () => LocalAutoBackupService.saveSettings(
          LocalAutoBackupSettings(
            enabled: false,
            locationPath: root.path,
            dailyCount: 7,
            weeklyCount: 4,
            monthlyCount: 3,
          ),
        ),
      );
      await tester.pumpWidget(VentioApp(
        store: fixture.store,
        afterLoginDelay: const Duration(milliseconds: 500),
        backupDelay: Duration.zero,
        backupNow: DateTime(2026, 2, 12, 3),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      var observed = before;
      for (var attempt = 0; attempt < 500; attempt++) {
        observed = StartupTimingService.snapshot()
            .where((record) =>
                record.label == 'ventio_app.run_local_backup_after_login')
            .length;
        if (observed > before) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(observed, before + 1,
          reason: 'the authenticated callback must run even when backup is ineligible');
      await tester.pump(const Duration(seconds: 5));
      expect(await tester.runAsync(root.exists), isFalse,
          reason: 'disabled backup must not create an archive directory');
      expect(LocalAutoBackupService.lastSuccessAt(), isNull);
      expect(await tester.runAsync(() => _readBackupMarker(fixture, 'settings')),
          isNull);
      expect(
        await tester.runAsync(
          () => _readBackupMarker(fixture, 'local_key_values'),
        ),
        isNull,
      );
    },
  );
}
