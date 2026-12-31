import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('local backup settings clamp retention and persist across service reload',
      () async {
    await support.readyPhase5SqliteStore();

    await LocalAutoBackupService.saveSettings(const LocalAutoBackupSettings(
      enabled: true,
      locationPath: '  isolated-backup-root  ',
      dailyCount: 0,
      weeklyCount: 999,
      monthlyCount: -4,
    ));

    final reloaded = await LocalAutoBackupService.loadSettings();
    expect(reloaded.enabled, isTrue);
    expect(reloaded.locationPath, 'isolated-backup-root');
    expect(reloaded.dailyCount, 1);
    expect(reloaded.weeklyCount, 52);
    expect(reloaded.monthlyCount, 1);
    expect(LocalDatabaseService.getString('local_auto_backup_enabled_v1'),
        'true');
    expect(LocalDatabaseService.getString('local_auto_backup_location_v1'),
        'isolated-backup-root');
    expect(LocalDatabaseService.getString('local_auto_backup_daily_count_v1'),
        '1');
    expect(LocalDatabaseService.getString('local_auto_backup_weekly_count_v1'),
        '52');
    expect(
        LocalDatabaseService.getString('local_auto_backup_monthly_count_v1'),
        '1');
  });

  test('manual backup writes an encrypted local archive without changing data',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w17-backup-product',
        code: 'W17-BACKUP',
        name: 'Backup fixture item',
        stock: 4,
        price: 12,
        cost: 7,
      ),
    );
    final before = await store.recovery.exportBackupJson();
    final root = await Directory.systemTemp.createTemp('ventio-w17-backup-');
    addTearDown(() => root.delete(recursive: true));

    final file = await LocalAutoBackupService.createBackupNow(
      store,
      settings: LocalAutoBackupSettings(
        enabled: false,
        locationPath: root.path,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ),
    );

    expect(await file.exists(), isTrue);
    expect(file.parent.path, '${root.path}${Platform.pathSeparator}Backup now');
    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    final manifestFile = archive.findFile('manifest.json');
    final backupFile = archive.findFile('backup.json');
    expect(manifestFile, isNotNull);
    expect(backupFile, isNotNull);
    final manifest = jsonDecode(utf8.decode(manifestFile!.content as List<int>))
        as Map<String, dynamic>;
    expect(manifest['type'], 'local-auto-backup');
    expect(manifest['reason'], 'manual');
    expect(manifest['encrypted'], isTrue);
    final encrypted = utf8.decode(backupFile!.content as List<int>);
    expect(encrypted, isNot(contains('Phase 5 Store')));
    expect(
      (jsonDecode(store.recovery.decryptBackupJson(
        encrypted,
        store.runtime.identity.recoveryKey,
      )) as Map<String, dynamic>)['products'],
      (jsonDecode(before) as Map<String, dynamic>)['products'],
    );
    expect(store.catalog.products.single.name, 'Backup fixture item');
  });

  test('local backup refuses a client before writing any artifact', () async {
    final store = await support.readyPhase5SqliteStore();
    final root = await Directory.systemTemp.createTemp('ventio-w17-client-');
    addTearDown(() => root.delete(recursive: true));
    final clientIdentity = store.runtime.identity.copyWith(
      deviceRole: DeviceRole.client,
      hostDeviceId: 'DV-HOST',
    );
    await store.runtime.updateIdentity(clientIdentity);

    await expectLater(
      LocalAutoBackupService.createBackupNow(
        store,
        settings: LocalAutoBackupSettings(
          enabled: true,
          locationPath: root.path,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 3,
        ),
      ),
      throwsA(isA<StateError>()),
    );
    expect(await root.list(recursive: true).toList(), isEmpty);
  });

  test('local backup rejects concurrent creation without a second artifact',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final root = await Directory.systemTemp.createTemp('ventio-w17-race-');
    addTearDown(() => root.delete(recursive: true));
    final settings = LocalAutoBackupSettings(
      enabled: true,
      locationPath: root.path,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );

    final first = LocalAutoBackupService.createBackupNow(
      store,
      settings: settings,
    );
    await expectLater(
      LocalAutoBackupService.createBackupNow(store, settings: settings),
      throwsA(isA<StateError>()),
    );
    await first;

    final artifacts = await Directory(
      '${root.path}${Platform.pathSeparator}Backup now',
    ).list().toList();
    expect(artifacts, hasLength(1));
    expect(artifacts.single, isA<File>());
  });

  test('local backup with an invalid recovery key leaves no backup artifact',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final root = await Directory.systemTemp.createTemp('ventio-w17-failure-');
    addTearDown(() => root.delete(recursive: true));
    await store.runtime.updateIdentity(
      store.runtime.identity.copyWith(recoveryKey: 'short'),
    );

    await expectLater(
      LocalAutoBackupService.createBackupNow(
        store,
        settings: LocalAutoBackupSettings(
          enabled: true,
          locationPath: root.path,
          dailyCount: 7,
          weeklyCount: 4,
          monthlyCount: 3,
        ),
      ),
      throwsA(isA<StateError>()),
    );

    final manualDirectory = Directory(
      '${root.path}${Platform.pathSeparator}Backup now',
    );
    expect(await manualDirectory.exists(), isTrue);
    expect(await manualDirectory.list().toList(), isEmpty);
    expect(LocalAutoBackupService.lastSuccessAt(), isNull);
    expect(store.runtime.identity.recoveryKey, 'short');
  });

  test('automatic local backup skips a client before touching its destination',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final root = await Directory.systemTemp.createTemp('ventio-w17-auto-client-');
    addTearDown(() => root.delete(recursive: true));
    await LocalAutoBackupService.saveSettings(LocalAutoBackupSettings(
      enabled: true,
      locationPath: root.path,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    ));
    await store.runtime.updateIdentity(store.runtime.identity.copyWith(
      deviceRole: DeviceRole.client,
      hostDeviceId: 'DV-W17-HOST',
    ));

    await LocalAutoBackupService.runDueBackup(store);

    expect(await root.list(recursive: true).toList(), isEmpty);
    expect(LocalAutoBackupService.lastSuccessAt(), isNull);
  });

  test('automatic local backup does not replace an existing daily archive',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final root = await Directory.systemTemp.createTemp('ventio-w17-auto-repeat-');
    addTearDown(() => root.delete(recursive: true));
    final settings = LocalAutoBackupSettings(
      enabled: true,
      locationPath: root.path,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    await LocalAutoBackupService.saveSettings(settings);
    final today = DateTime.now();
    final stamp = '${today.year.toString().padLeft(4, '0')}_'
        '${today.month.toString().padLeft(2, '0')}_'
        '${today.day.toString().padLeft(2, '0')}';
    final dailyDirectory = Directory(
      '${root.path}${Platform.pathSeparator}Daily',
    );
    await dailyDirectory.create(recursive: true);
    final existing = File(
      '${dailyDirectory.path}${Platform.pathSeparator}ventio_daily_$stamp.vtb',
    );
    final originalBytes = <int>[9, 4, 2, 7];
    await existing.writeAsBytes(originalBytes, flush: true);

    await LocalAutoBackupService.runDueBackup(store);

    expect(await existing.readAsBytes(), originalBytes);
    expect(await dailyDirectory.list().length, 1);
    expect(LocalAutoBackupService.lastSuccessAt(), isNull);
  });
}
