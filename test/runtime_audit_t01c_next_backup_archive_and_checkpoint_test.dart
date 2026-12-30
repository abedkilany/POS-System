import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

import 'runtime_audit_t01c_m03_fixture.dart' as m03;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-012.sync / AUX-013.retry_idempotency: archive preserves local sync state and checkpoint replay is stable',
    () async {
      final root = await Directory.systemTemp.createTemp('r18-a05-archive-');
      final databaseFile = File('${root.path}/checkpoint.sqlite');
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secureValues,
      );
      addTearDown(() async {
        await fixture.close();
        if (await root.exists()) await root.delete(recursive: true);
      });
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r18-a05-aux012-013-actor',
          fullName: 'R18 A05 backup actor',
          username: 'r18-a05-backup-actor',
          passwordHash: '',
          roleId: 'r18-a05-backup-role',
        ),
        currentRole: 'r18-a05-backup-role',
        permissions: {
          AppPermission.backupExport,
          AppPermission.maintenanceManage,
        },
        rememberLogin: false,
      );
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          recoveryKey: 'RK-R18-A05-BACKUP-ARCHIVE',
        ),
      );
      await LocalAutoBackupService.saveSettings(
        LocalAutoBackupSettings(
          enabled: true,
          locationPath: root.path,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 3,
        ),
      );
      final syncAt = DateTime.utc(2026, 2, 13, 2, 55);
      const syncId = 'r18-a05-aux012-local-sync-change';
      await LocalDatabaseService.upsertSyncChange(
        SyncChange(
          id: syncId,
          entityType: 'customer',
          entityId: 'r18-a05-aux012-customer',
          operation: 'update',
          deviceId: fixture.store.runtime.identity.deviceId,
          storeId: fixture.store.runtime.identity.storeId,
          branchId: fixture.store.runtime.identity.branchId,
          createdAt: syncAt,
          payload: const <String, dynamic>{
            'id': 'r18-a05-aux012-customer',
            'name': 'Archived local sync state',
          },
        ),
      );
      await LocalDatabaseService.upsertSyncQueueItem(
        SyncQueueItem(
          id: 'r18-a05-aux012-local-sync-queue',
          changeId: syncId,
          target: 'host',
          status: 'pending',
          attempts: 0,
          createdAt: syncAt,
          updatedAt: syncAt,
        ),
      );
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_changes_v1');
      await fixture.store.runtime.refreshAfterDatabaseChange('sync_queue_v1');
      final expectedChanges = fixture.store.sync.changes
          .map((change) => change.toJson())
          .toList();
      final expectedQueue = fixture.store.sync.queue
          .map((entry) => entry.toJson())
          .toList();
      expect(
        expectedChanges.map((change) => change['id']),
        contains(syncId),
      );
      expect(
        expectedQueue.map((item) => item['changeId']),
        contains(syncId),
      );
      final queuedBefore = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue',
      ).getSingle();
      final dueAt = DateTime(2026, 2, 13, 3);
      await LocalAutoBackupService.runDueBackup(fixture.store, now: dueAt);

      final automatic = File(
        '${root.path}${Platform.pathSeparator}Daily${Platform.pathSeparator}'
        'ventio_daily_2026_02_13.vtb',
      );
      final autoArchive = ZipDecoder().decodeBytes(
        await automatic.readAsBytes(),
        verify: true,
      );
      final encrypted = fixture.store.recovery
          .extractBackupJsonFromLocalBackupArchiveBytes(
        await automatic.readAsBytes(),
      );
      final clear = fixture.store.recovery.decryptBackupJson(
        encrypted,
        fixture.store.runtime.identity.recoveryKey,
      );
      final payload = jsonDecode(clear) as Map<String, dynamic>;
      expect(autoArchive.findFile('manifest.json'), isNotNull);
      expect(payload['syncChanges'], expectedChanges);
      expect(payload['syncQueue'], expectedQueue);
      expect(fixture.store.recovery.validateBackupJson(clear).isValid, isTrue);
      final localBackupSource = await File(
        'lib/core/services/local_auto_backup_service_io.dart',
      ).readAsString();
      expect(
        localBackupSource,
        contains('store.recovery.exportEncryptedBackupJson'),
      );
      expect(localBackupSource, isNot(contains('DirectControlPlaneService')));
      expect(localBackupSource, isNot(contains('UnifiedSyncFactory')));
      expect(localBackupSource, isNot(contains('sendHostHeartbeat')));

      final recovery = DisasterRecoveryService(fixture.store);
      const firstIntent = 'r18-a05-checkpoint-intent-one';
      const nextIntent = 'r18-a05-checkpoint-intent-two';
      final first = await recovery.createVerifiedCheckpoint(
        operationId: firstIntent,
      );
      final replay = await recovery.createVerifiedCheckpoint(
        operationId: firstIntent,
      );
      final deliberate = await recovery.createVerifiedCheckpoint(
        operationId: nextIntent,
      );
      expect(first.ok, isTrue);
      expect(replay.path, first.path);
      expect(deliberate.path, isNot(first.path));
      final checkpoints = await Directory(
        '${root.path}${Platform.pathSeparator}Recovery checkpoints',
      )
          .list(followLinks: false)
          .where((entry) => entry is File && entry.path.endsWith('.vtb'))
          .toList();
      expect(checkpoints, hasLength(2));
      final auditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'recovery_checkpoint_created'",
      ).getSingle();
      expect(auditCount.read<int>('row_count'), 2);
      final syncRows = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue',
      ).getSingle();
      expect(syncRows.read<int>('row_count'), queuedBefore.read<int>('row_count'));

      final firstPath = first.path;
      await fixture.close();
      fixture = await M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secureValues,
      );
      final afterReopen = await DisasterRecoveryService(fixture.store)
          .createVerifiedCheckpoint(operationId: firstIntent);
      expect(afterReopen.path, firstPath);
      final reopenedCheckpoints = await Directory(
        '${root.path}${Platform.pathSeparator}Recovery checkpoints',
      )
          .list(followLinks: false)
          .where((entry) => entry is File && entry.path.endsWith('.vtb'))
          .toList();
      expect(reopenedCheckpoints, hasLength(2));
      final reopenedAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'recovery_checkpoint_created'",
      ).getSingle();
      expect(reopenedAuditCount.read<int>('row_count'), 2);
    },
  );

  testWidgets(
    'AUX-013: mounted maintenance checkpoint retries the same verified artifact after audit failure and reopen',
    (tester) async {
      m03.m03UseWideView(tester);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-a05-aux013-mounted-'),
      ))!;
      final databaseFile = File('${directory.path}/maintenance.sqlite');
      final secureValues = <String, String>{};
      final root = Directory('${directory.path}/backups');
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
        await tester.runAsync(() async {
          if (await directory.exists()) await directory.delete(recursive: true);
        });
      });

      Future<void> prepareAuthorizedMaintenanceSession() async {
        await fixture.store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'r18-a05-aux013-maintenance-actor',
            fullName: 'R18 A05 checkpoint actor',
            username: 'r18-a05-checkpoint-actor',
            passwordHash: '',
            roleId: 'r18-a05-checkpoint-role',
          ),
          currentRole: 'r18-a05-checkpoint-role',
          permissions: {
            AppPermission.maintenanceManage,
            AppPermission.backupExport,
          },
          rememberLogin: false,
        );
        await fixture.store.runtime.updateIdentityDuringSetup(
          fixture.store.runtime.identity.copyWith(
            recoveryKey: 'RK-R18-A05-MOUNTED-CHECKPOINT',
          ),
        );
        await LocalAutoBackupService.saveSettings(
          LocalAutoBackupSettings(
            enabled: true,
            locationPath: root.path,
            dailyCount: 7,
            weeklyCount: 4,
            monthlyCount: 3,
          ),
        );
      }

      Future<void> tapCheckpoint() async {
        await tester.pumpWidget(
          m03.m03App(MaintenancePage(store: fixture.store)),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        final tr = AppLocalizations.of(
          tester.element(find.byType(MaintenancePage)),
        );
        final checkpoint = find.widgetWithText(
          FilledButton,
          tr.text('create_recovery_checkpoint'),
        );
        expect(tester.widget<FilledButton>(checkpoint).onPressed, isNotNull);
        await tester.tap(checkpoint);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await prepareAuthorizedMaintenanceSession();
      await fixture.database.customStatement('''
        CREATE TRIGGER fail_r18_checkpoint_audit
        BEFORE INSERT ON audit_logs
        WHEN NEW.action = 'recovery_checkpoint_created'
        BEGIN SELECT RAISE(ABORT, 'fixture checkpoint audit failure'); END;
      ''');
      await tapCheckpoint();
      expect(
        find.textContaining('fixture checkpoint audit failure'),
        findsOneWidget,
      );
      final checkpointDirectory = Directory(
        '${root.path}${Platform.pathSeparator}Recovery checkpoints',
      );
      final firstArtifacts = (await tester.runAsync(
        () => checkpointDirectory
            .list(followLinks: false)
            .where((entry) => entry is File && entry.path.endsWith('.vtb'))
            .cast<File>()
            .toList(),
      ))!;
      expect(firstArtifacts, hasLength(1));
      final firstPath = firstArtifacts.single.path;
      final firstBytes =
          await tester.runAsync(firstArtifacts.single.readAsBytes);
      final firstArchive = ZipDecoder().decodeBytes(firstBytes!, verify: true);
      final firstManifest = jsonDecode(
        utf8.decode(
          firstArchive.findFile('manifest.json')!.content as List<int>,
        ),
      ) as Map<String, dynamic>;
      expect(firstManifest['reason'], 'disaster_recovery_checkpoint');
      expect(firstManifest['operationId'], isA<String>());
      expect(firstManifest['operationId'], isNotEmpty);
      final failedAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'recovery_checkpoint_created'",
      ).getSingle();
      expect(failedAuditCount.read<int>('row_count'), 0);

      await fixture.database.customStatement(
        'DROP TRIGGER fail_r18_checkpoint_audit',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      await prepareAuthorizedMaintenanceSession();
      await tapCheckpoint();

      final replayedArtifacts = (await tester.runAsync(
        () => checkpointDirectory
            .list(followLinks: false)
            .where((entry) => entry is File && entry.path.endsWith('.vtb'))
            .cast<File>()
            .toList(),
      ))!;
      expect(replayedArtifacts, hasLength(1));
      expect(replayedArtifacts.single.path, firstPath);
      expect(
        await tester.runAsync(replayedArtifacts.single.readAsBytes),
        firstBytes,
      );
      final replayedArchive = ZipDecoder().decodeBytes(
        firstBytes!,
        verify: true,
      );
      final replayedManifest = jsonDecode(
        utf8.decode(
          replayedArchive.findFile('manifest.json')!.content as List<int>,
        ),
      ) as Map<String, dynamic>;
      expect(replayedManifest['operationId'], firstManifest['operationId']);
      final audit = await fixture.database.customSelect(
        "SELECT details FROM audit_logs "
        "WHERE action = 'recovery_checkpoint_created'",
      ).getSingle();
      expect(audit.read<String>('details'), contains(firstPath));
    },
  );
}
