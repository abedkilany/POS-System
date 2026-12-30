import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUD-T01C-R19-AUX013 recovery checkpoint retries after late audit failure and SQLite reopen', () async {
    final root = await Directory.systemTemp.createTemp('r19-checkpoint-');
    addTearDown(() => root.delete(recursive: true));
    final databaseFile = File('${root.path}/checkpoint.sqlite');
    final backupRoot = Directory('${root.path}/backups');
    final secureValues = <String, String>{};
    var fixture = await M03Fixture.open(file: databaseFile, secureStorageValues: secureValues);
    addTearDown(() => fixture.close());
    await fixture.store.runtime.updateIdentityDuringSetup(
      fixture.store.runtime.identity.copyWith(recoveryKey: 'RK-R19-CHECKPOINT-TEST'),
    );
    await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
      enabled: true, locationPath: backupRoot.path,
      dailyCount: 7, weeklyCount: 4, monthlyCount: 3,
    ));
    const operationKey = 'local_auto_backup_recovery_operation_v1';
    final recoveryDir = Directory('${backupRoot.path}${Platform.pathSeparator}Recovery checkpoints');
    Future<List<File>> artifacts() async => (await recoveryDir.list().toList())
        .whereType<File>().where((f) => f.path.endsWith('.vtb')).toList();
    Future<int> auditCount() async => (await fixture.database.customSelect(
      "SELECT COUNT(*) AS c FROM audit_logs WHERE action = 'recovery_checkpoint_created'",
    ).getSingle()).read<int>('c');
    final oldAudits = await auditCount();
    await fixture.database.customStatement("""
      CREATE TEMP TRIGGER r19_reject_checkpoint_audit
      BEFORE INSERT ON audit_logs
      WHEN NEW.action = 'recovery_checkpoint_created'
      BEGIN SELECT RAISE(ABORT, 'R19 checkpoint audit failure'); END
    """);
    try {
      await expectLater(
        DisasterRecoveryService(fixture.store).createVerifiedCheckpoint(),
        throwsA(predicate<Object>((e) => e.toString().contains('R19 checkpoint audit failure'))),
      );
      expect(await auditCount(), oldAudits);
      expect(await artifacts(), hasLength(1));
    } finally {
      await fixture.database.customStatement('DROP TRIGGER IF EXISTS r19_reject_checkpoint_audit');
    }
    final intent = LocalDatabaseService.getString(operationKey)!;
    expect(intent, isNotEmpty);
    final original = (await artifacts()).single;
    final originalBytes = await original.readAsBytes();
    await fixture.close();
    fixture = await M03Fixture.open(file: databaseFile, secureStorageValues: secureValues);
    await fixture.store.runtime.updateIdentityDuringSetup(
      fixture.store.runtime.identity.copyWith(recoveryKey: 'RK-R19-CHECKPOINT-TEST'),
    );
    final recovery = DisasterRecoveryService(fixture.store);
    expect(LocalDatabaseService.getString(operationKey), intent);
    final retry = await recovery.createVerifiedCheckpoint();
    expect(retry.ok, isTrue);
    expect(retry.path, original.path);
    expect(await original.readAsBytes(), originalBytes);
    expect(await artifacts(), hasLength(1));
    expect(await auditCount(), oldAudits + 1);
    final repeat = await recovery.createVerifiedCheckpoint(operationId: intent);
    expect(repeat.path, original.path);
    expect(await auditCount(), oldAudits + 1);
    final next = await recovery.createVerifiedCheckpoint();
    expect(next.ok, isTrue);
    expect(next.path, isNot(original.path));
    expect(await artifacts(), hasLength(2));
    expect(await auditCount(), oldAudits + 2);
  });

  test('AUD-T01C-R19-AUX012 archive holds local sync state, not peer delivery', () async {
    final root = await Directory.systemTemp.createTemp('r19-archive-');
    addTearDown(() => root.delete(recursive: true));
    final fixture = await M03Fixture.open();
    await fixture.store.runtime.updateIdentityDuringSetup(
      fixture.store.runtime.identity.copyWith(recoveryKey: 'RK-R19-AUTOMATIC-TEST'),
    );
    await fixture.store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'r19-archive-product', code: 'R19-ARCHIVE', stock: 0,
    ));
    await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
      enabled: true, locationPath: root.path, dailyCount: 7, weeklyCount: 4, monthlyCount: 3,
    ));
    final changes = fixture.store.sync.changes.map((e) => e.toJson()).toList();
    final queue = fixture.store.sync.queue.map((e) => e.toJson()).toList();
    expect(changes, isNotEmpty);
    final due = DateTime(2026, 2, 13, 3);
    await LocalAutoBackupService.runDueBackup(fixture.store, now: due);
    final artifact = File('${root.path}${Platform.pathSeparator}Daily${Platform.pathSeparator}ventio_daily_2026_02_13.vtb');
    final bytes = await artifact.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    expect(archive.findFile('manifest.json'), isNotNull);
    final encrypted = fixture.store.recovery.extractBackupJsonFromLocalBackupArchiveBytes(bytes);
    final clear = fixture.store.recovery.decryptBackupJson(encrypted, fixture.store.runtime.identity.recoveryKey);
    expect(fixture.store.recovery.validateBackupJson(clear).isValid, isTrue);
    final payload = jsonDecode(clear) as Map<String, dynamic>;
    expect(payload['syncChanges'], changes);
    expect(payload['syncQueue'], queue);
    expect(fixture.store.sync.changes.map((e) => e.toJson()).toList(), changes);
    expect(fixture.store.sync.queue.map((e) => e.toJson()).toList(), queue);
  });
  test('AUD-T01C-R19-AUX026 due backup marker failure preserves verified artifact for retry', () async {
    final root = await Directory.systemTemp.createTemp('r19-due-');
    addTearDown(() => root.delete(recursive: true));
    final dbFile = File('${root.path}/due.sqlite');
    final backupRoot = Directory('${root.path}/backups');
    final secure = <String, String>{};
    var fixture = await M03Fixture.open(file: dbFile, secureStorageValues: secure);
    addTearDown(() => fixture.close());
    await fixture.store.runtime.updateIdentityDuringSetup(
      fixture.store.runtime.identity.copyWith(recoveryKey: 'RK-R19-DUE-TEST'),
    );
    await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
      enabled: true, locationPath: backupRoot.path, dailyCount: 7, weeklyCount: 4, monthlyCount: 3,
    ));
    const key = 'local_auto_backup_last_success_v1';
    final before = LocalDatabaseService.getString(key);
    final due = DateTime(2026, 2, 12, 3);
    final file = File('${backupRoot.path}${Platform.pathSeparator}Daily${Platform.pathSeparator}ventio_daily_2026_02_12.vtb');
    await fixture.database.customStatement("""
      CREATE TEMP TRIGGER r19_reject_daily_marker BEFORE INSERT ON settings
      WHEN NEW.key = 'local_auto_backup_last_success_v1'
      BEGIN SELECT RAISE(ABORT, 'R19 marker failure'); END
    """);
    try {
      await expectLater(LocalAutoBackupService.runDueBackup(fixture.store, now: due),
        throwsA(predicate<Object>((error) => error.toString().contains('R19 marker failure'))));
      expect(await file.exists(), isTrue);
      expect(LocalDatabaseService.getString(key), before);
    } finally {
      await fixture.database.customStatement('DROP TRIGGER IF EXISTS r19_reject_daily_marker');
    }
    final bytes = await file.readAsBytes();
    final encrypted = fixture.store.recovery.extractBackupJsonFromLocalBackupArchiveBytes(bytes);
    final clear = fixture.store.recovery.decryptBackupJson(encrypted, fixture.store.runtime.identity.recoveryKey);
    expect(fixture.store.recovery.validateBackupJson(clear).isValid, isTrue);
    await fixture.close();
    fixture = await M03Fixture.open(file: dbFile, secureStorageValues: secure);
    await fixture.store.runtime.updateIdentityDuringSetup(
      fixture.store.runtime.identity.copyWith(recoveryKey: 'RK-R19-DUE-TEST'),
    );
    expect(LocalDatabaseService.getString(key), before);
    await LocalAutoBackupService.runDueBackup(fixture.store, now: due);
    expect(LocalAutoBackupService.lastSuccessAt(), due);
    expect(await file.readAsBytes(), bytes);
    final files = (await file.parent.list().toList()).whereType<File>().where((f) => f.path.endsWith('.vtb'));
    expect(files, hasLength(1));
    final marker = await fixture.database.customSelect("SELECT value FROM settings WHERE key = 'local_auto_backup_last_success_v1'").getSingle();
    expect(DateTime.parse(marker.read<String>('value')), due);
  });
}
