import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUX-010 after-login startup writes one recoverable archive across app restart',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('audit-r18-a05-aux010-'),
      ))!;
      final databaseFile = File('${directory.path}/startup.sqlite');
      final backupRoot = Directory('${directory.path}/automatic-backups');
      final dueAt = DateTime(2026, 2, 11, 3);
      var startupRuns = 0;
      M03Fixture? fixture;

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await fixture?.close();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      Future<void> startAndWait() async {
        final completed = Completer<void>();
        await tester.pumpWidget(
          VentioApp(
            store: fixture!.store,
            localBackupAfterLoginDelay: Duration.zero,
            localBackupAfterLogin: (store) async {
              try {
                await LocalAutoBackupService.runDueBackup(store, now: dueAt);
                startupRuns++;
                completed.complete();
              } catch (error, stackTrace) {
                completed.completeError(error, stackTrace);
                rethrow;
              }
            },
          ),
        );
        await tester.runAsync(
          () => completed.future.timeout(const Duration(seconds: 20)),
        );
      }

      fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      await LocalAutoBackupService.saveSettings(
        LocalAutoBackupSettings(
          enabled: true,
          locationPath: backupRoot.path,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 3,
        ),
      );
      await startAndWait();

      final dailyDirectory =
          Directory('${backupRoot.path}${Platform.pathSeparator}Daily');
      var artifacts = await dailyDirectory
          .list(followLinks: false)
          .where((entity) =>
              entity is File && entity.path.toLowerCase().endsWith('.vtb'))
          .cast<File>()
          .toList();
      expect(startupRuns, 1);
      expect(artifacts, hasLength(1));
      final firstBytes = await artifacts.single.readAsBytes();
      final firstArchive = ZipDecoder().decodeBytes(firstBytes);
      final encrypted = fixture!.store.recovery
          .extractBackupJsonFromLocalBackupArchiveBytes(firstBytes);
      final clearPayload = fixture!.store.recovery.decryptBackupJson(
        encrypted,
        fixture!.store.runtime.identity.recoveryKey,
      );
      expect(
        fixture!.store.recovery.validateBackupJson(clearPayload).isValid,
        isTrue,
      );
      expect(firstArchive.findFile('backup.json'), isNotNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await fixture!.close();
      fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      await startAndWait();

      artifacts = await dailyDirectory
          .list(followLinks: false)
          .where((entity) =>
              entity is File && entity.path.toLowerCase().endsWith('.vtb'))
          .cast<File>()
          .toList();
      expect(startupRuns, 2);
      expect(artifacts, hasLength(1));
      expect(await artifacts.single.readAsBytes(), firstBytes);
      final manifest = jsonDecode(
        utf8.decode(firstArchive.findFile('manifest.json')!.content as List<int>),
      ) as Map<String, dynamic>;
      expect(manifest['reason'], 'auto');
      expect(manifest['encrypted'], isTrue);
    },
  );
}
