import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

final _dueAt = DateTime(2026, 2, 11, 3);

Future<void> _enableLocalBackup(Directory directory) =>
    LocalAutoBackupService.saveSettings(
      LocalAutoBackupSettings(
        enabled: true,
        locationPath: directory.path,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ),
    );

Future<List<File>> _dailyArtifacts(Directory directory) async =>
    Directory('${directory.path}${Platform.pathSeparator}Daily')
        .list(followLinks: false)
        .where((entity) =>
            entity is File && entity.path.toLowerCase().endsWith('.vtb'))
        .cast<File>()
        .toList();

Future<void> _startAfterLogin(
  WidgetTester tester,
  M03Fixture fixture,
  Future<void> Function(AppStore store) runBackup,
) async {
  final completed = Completer<void>();
  await tester.pumpWidget(
    VentioApp(
      store: fixture.store,
      localBackupAfterLoginDelay: Duration.zero,
      localBackupAfterLogin: (store) async {
        try {
          await runBackup(store);
        } finally {
          if (!completed.isCompleted) completed.complete();
        }
      },
    ),
  );
  await tester.runAsync(
    () => completed.future.timeout(const Duration(seconds: 20)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUX-026 after-login callback reaches local archive and recovery readback',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('audit-r18-a05-aux026-cross-'),
      ))!;
      final fixture = (await tester.runAsync(M03Fixture.open))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await fixture.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      await _enableLocalBackup(directory);

      await _startAfterLogin(
        tester,
        fixture,
        (store) => LocalAutoBackupService.runDueBackup(store, now: _dueAt),
      );

      final artifacts = await _dailyArtifacts(directory);
      expect(artifacts, hasLength(1));
      final bytes = await artifacts.single.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      final encrypted = fixture.store.recovery
          .extractBackupJsonFromLocalBackupArchiveBytes(bytes);
      final payload = fixture.store.recovery.decryptBackupJson(
        encrypted,
        fixture.store.runtime.identity.recoveryKey,
      );
      final manifest = jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.content as List<int>),
      ) as Map<String, dynamic>;
      expect(manifest['reason'], 'auto');
      expect(fixture.store.recovery.validateBackupJson(payload).isValid, isTrue);
      expect(fixture.store.recovery.inspectBackupJson(payload).summary, isNotNull);
    },
  );

  testWidgets(
    'AUX-026 overlapping after-login backup calls persist one artifact',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('audit-r18-a05-aux026-conc-'),
      ))!;
      final fixture = (await tester.runAsync(M03Fixture.open))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await fixture.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      await _enableLocalBackup(directory);

      await _startAfterLogin(
        tester,
        fixture,
        (store) => Future.wait<void>(<Future<void>>[
          LocalAutoBackupService.runDueBackup(store, now: _dueAt),
          LocalAutoBackupService.runDueBackup(store, now: _dueAt),
        ]),
      );

      expect(await _dailyArtifacts(directory), hasLength(1));
      expect(LocalAutoBackupService.lastSuccessAt(), _dueAt);
    },
  );

  testWidgets(
    'AUX-026 after-login metadata failure retains the prior checkpoint and verified archive',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('audit-r18-a05-aux026-fail-'),
      ))!;
      final databaseFile = File('${directory.path}/startup.sqlite');
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await fixture.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final backupRoot = Directory('${directory.path}/automatic-backups');
      await _enableLocalBackup(backupRoot);
      final priorSuccess = DateTime.utc(2025, 12, 31, 23, 59);
      await LocalDatabaseService.setString(
        'local_auto_backup_last_success_v1',
        priorSuccess.toIso8601String(),
      );
      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER r18_local_backup_marker_fault
        BEFORE INSERT ON settings
        WHEN NEW.key = 'local_auto_backup_last_success_v1'
        BEGIN SELECT RAISE(ABORT, 'r18 local backup marker fault'); END
      ''');

      await _startAfterLogin(
        tester,
        fixture,
        (store) async {
          try {
            await LocalAutoBackupService.runDueBackup(store, now: _dueAt);
          } on Object {
            // The production after-login wrapper records service failure and
            // allows its independent Drive backup stage to continue.
          }
        },
      );

      expect(LocalAutoBackupService.lastSuccessAt(), priorSuccess);
      final persistedCheckpoint = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'local_auto_backup_last_success_v1'",
      ).getSingle();
      expect(
        DateTime.parse(persistedCheckpoint.read<String>('value')),
        priorSuccess,
      );
      final artifacts = await _dailyArtifacts(backupRoot);
      expect(artifacts, hasLength(1));
      final bytes = await artifacts.single.readAsBytes();
      final encrypted = fixture.store.recovery
          .extractBackupJsonFromLocalBackupArchiveBytes(bytes);
      final clearPayload = fixture.store.recovery.decryptBackupJson(
        encrypted,
        fixture.store.runtime.identity.recoveryKey,
      );
      expect(fixture.store.recovery.validateBackupJson(clearPayload).isValid, isTrue);
      expect(
        LocalAutoBackupService.status.value.lastError,
        contains('r18 local backup marker fault'),
      );
    },
  );
}
