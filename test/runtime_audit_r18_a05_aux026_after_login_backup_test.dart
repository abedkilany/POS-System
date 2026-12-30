import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/startup_timing_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUX-026: authenticated due callback reuses its verified artifact after marker-write recovery',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-a05-aux026-'),
      ))!;
      final databaseFile = File('${directory.path}/retry.sqlite');
      final root = Directory('${directory.path}/backups');
      final dueAt = DateTime(2026, 2, 12, 3);
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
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
        final observed = await tester.runAsync(() async {
          final timer = Stopwatch()..start();
          while (timer.elapsed < const Duration(seconds: 5)) {
            final attempts = StartupTimingService.snapshot()
                .where((record) =>
                    record.label ==
                    'ventio_app.run_local_backup_after_login')
                .length;
            if (attempts >= count) return attempts;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          throw StateError('After-login backup callback did not complete.');
        });
        expect(observed, count);
      }

      await mountAndAdvance();
      await waitForBackupAttemptCount(priorBackupAttemptCount + 1);
      LocalAutoBackupService.status.removeListener(overlapDueBackup);
      await overlap;
      expect(overlapStarted, isTrue);
      final artifact = File(
        '${root.path}${Platform.pathSeparator}Daily${Platform.pathSeparator}'
        'ventio_daily_2026_02_12.vtb',
      );
      expect(await tester.runAsync(artifact.exists), isTrue);
      expect(LocalAutoBackupService.lastSuccessAt(), isNull);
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
        () => M03Fixture.open(file: databaseFile),
      ))!;
      await mountAndAdvance();
      await waitForBackupAttemptCount(priorBackupAttemptCount + 2);

      expect(LocalAutoBackupService.lastSuccessAt(), dueAt);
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
}
