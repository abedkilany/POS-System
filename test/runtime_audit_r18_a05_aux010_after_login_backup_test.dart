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
    'AUX-010: authenticated VentioApp startup creates one verified durable daily backup',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-a05-aux010-'),
      ))!;
      final databaseFile = File('${directory.path}/startup.sqlite');
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      final root = Directory('${directory.path}/backups');
      final backupNow = DateTime(2026, 2, 11, 3);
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

      Future<void> mountAndAdvance() async {
        await tester.pumpWidget(VentioApp(
          store: fixture.store,
          afterLoginDelay: const Duration(milliseconds: 500),
          backupDelay: Duration.zero,
          backupNow: backupNow,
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
      final day = backupNow;
      final daily = File(
        '${root.path}${Platform.pathSeparator}Daily${Platform.pathSeparator}'
        'ventio_daily_${day.year.toString().padLeft(4, '0')}_'
        '${day.month.toString().padLeft(2, '0')}_'
        '${day.day.toString().padLeft(2, '0')}.vtb',
      );
      final bytes = (await tester.runAsync(daily.readAsBytes))!;
      expect(bytes, isNotEmpty);
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      final manifest = jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.content as List<int>),
      ) as Map<String, dynamic>;
      expect(manifest['reason'], 'auto');
      final encrypted = fixture.store.recovery
          .extractBackupJsonFromLocalBackupArchiveBytes(bytes);
      final clear = fixture.store.recovery.decryptBackupJson(
        encrypted,
        fixture.store.runtime.identity.recoveryKey,
      );
      expect(fixture.store.recovery.validateBackupJson(clear).isValid, isTrue);
      final firstMarker = LocalAutoBackupService.lastSuccessAt();
      expect(firstMarker, backupNow);
      final firstStat = (await tester.runAsync(daily.stat))!;
      final recoveryKey = fixture.store.runtime.identity.recoveryKey;

      // A fresh parent with the same durable database must recognize the archive.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      expect(fixture.store.runtime.identity.recoveryKey, recoveryKey);
      expect(LocalAutoBackupService.lastSuccessAt(), firstMarker);
      await mountAndAdvance();
      await waitForBackupAttemptCount(priorBackupAttemptCount + 2);
      final reopenedBytes = (await tester.runAsync(daily.readAsBytes))!;
      final reopenedStat = (await tester.runAsync(daily.stat))!;
      expect(reopenedBytes, bytes);
      expect(reopenedStat.size, firstStat.size);
      expect(reopenedStat.modified, firstStat.modified);
      expect(reopenedStat.changed, firstStat.changed);
      expect(LocalAutoBackupService.lastSuccessAt(), firstMarker);
      expect(fixture.store.runtime.isReady, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(fixture.store.runtime.isReady, isTrue);
    },
  );
}
