import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-012.sync: automatic archive preserves the encrypted full-device payload for recovery parsing',
    () async {
      final fixture = await M03Fixture.open();
      final directory = await Directory.systemTemp.createTemp(
        'r17_a05_aux012_sync_',
      );
      addTearDown(() => directory.delete(recursive: true));
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w1-aux012-sync-actor',
          fullName: 'R17 AUX-012 sync actor',
          username: 'r17-a05-w1-aux012-sync-actor',
          passwordHash: '',
          roleId: 'r17-a05-w1-aux012-sync-role',
        ),
        currentRole: 'r17-a05-w1-aux012-sync-role',
        permissions: {AppPermission.backupExport},
        rememberLogin: false,
      );
      await LocalAutoBackupService.saveSettings(
        LocalAutoBackupSettings(
          enabled: true,
          locationPath: directory.path,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 3,
        ),
      );

      final dueAt = DateTime(2026, 2, 11, 2, 30);
      final expectedChanges = fixture.store.sync.changes
          .map((change) => change.toJson())
          .toList();
      final expectedQueue = fixture.store.sync.queue
          .map((item) => item.toJson())
          .toList();
      await LocalAutoBackupService.runDueBackup(fixture.store, now: dueAt);

      final artifact = File(
        '${directory.path}${Platform.pathSeparator}Daily${Platform.pathSeparator}ventio_daily_2026_02_11.vtb',
      );
      expect(await artifact.exists(), isTrue);
      final archive = ZipDecoder().decodeBytes(await artifact.readAsBytes());
      final manifest = jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.content as List<int>),
      ) as Map<String, dynamic>;
      expect(manifest['content'], 'backup.json');
      expect(manifest['reason'], 'auto');
      final encrypted = fixture.store.recovery
          .extractBackupJsonFromLocalBackupArchiveBytes(
        await artifact.readAsBytes(),
      );
      expect(fixture.store.recovery.isEncryptedBackupJson(encrypted), isTrue);
      final payloadJson = fixture.store.recovery.decryptBackupJson(
        encrypted,
        fixture.store.runtime.identity.recoveryKey,
      );
      final payload = jsonDecode(payloadJson) as Map<String, dynamic>;

      expect(payload['backupType'], 'full_device_backup');
      expect(
        Map<String, dynamic>.from(payload['appIdentity'] as Map)['storeId'],
        fixture.store.runtime.identity.storeId,
      );
      expect(payload['syncChanges'], expectedChanges);
      expect(payload['syncQueue'], expectedQueue);
      expect(payload['localDatabaseEntries'], isA<Map<String, dynamic>>());

      final receiverPlan = fixture.store.recovery.inspectBackupJson(payloadJson);
      final receiverResult = fixture.store.recovery.validateBackupJson(payloadJson);
      expect(receiverResult.isValid, isTrue);
      expect(receiverResult.summary?.storeName, receiverPlan.summary.storeName);
      expect(
        receiverPlan.sections.map((section) => section.id),
        containsAll(<String>[
          'products',
          'customers',
          'sales',
          'suppliers',
          'expenses',
        ]),
      );
      expect(LocalAutoBackupService.lastSuccessAt(), dueAt);
    },
  );
}
