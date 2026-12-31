import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openLocalSettingsDatabase(File file) async {
  final database = VentioDriftDatabase(NativeDatabase(file));
  await database.initializeFoundation();
  await LocalDatabaseService.useSqliteDatabaseForTesting(database);
  return database;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-027 local backup settings survive reopening the SQLite store',
      () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    await LocalDatabaseService.resetForTesting();
    final directory = await Directory.systemTemp.createTemp('m03-local-backup-settings-');
    addTearDown(() async {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    });
    final file = File('${directory.path}/settings.sqlite');

    final firstDatabase = VentioDriftDatabase(NativeDatabase(file));
    await firstDatabase.initializeFoundation();
    await BusinessSqliteStore.markFreshInstallValidated(firstDatabase);
    await SyncSqliteStore.markSyncMigrationCompleted(firstDatabase);
    await LocalDatabaseService.useSqliteDatabaseForTesting(firstDatabase);
    const saved = LocalAutoBackupSettings(
      enabled: true,
      locationPath: '/m03-fixture/local-backups',
      dailyCount: 11,
      weeklyCount: 5,
      monthlyCount: 2,
    );
    await LocalAutoBackupService.saveSettings(saved);
    final firstRows = await firstDatabase.customSelect('''
      SELECT key, value FROM settings
       WHERE key IN (
         'local_auto_backup_enabled_v1',
         'local_auto_backup_location_v1',
         'local_auto_backup_daily_count_v1',
         'local_auto_backup_weekly_count_v1',
         'local_auto_backup_monthly_count_v1'
       ) ORDER BY key
    ''').get();
    expect(firstRows, hasLength(5));

    await LocalDatabaseService.resetForTesting();
    final reopenedDatabase = await _openLocalSettingsDatabase(file);
    final reopenedSettings = await LocalAutoBackupService.loadSettings();
    final reopenedRows = await reopenedDatabase.customSelect('''
      SELECT key, value FROM settings
       WHERE key IN (
         'local_auto_backup_enabled_v1',
         'local_auto_backup_location_v1',
         'local_auto_backup_daily_count_v1',
         'local_auto_backup_weekly_count_v1',
         'local_auto_backup_monthly_count_v1'
       ) ORDER BY key
    ''').get();

    expect(reopenedRows.map((row) => row.data), firstRows.map((row) => row.data));
    expect(reopenedSettings.enabled, isTrue);
    expect(reopenedSettings.locationPath, saved.locationPath);
    expect(reopenedSettings.dailyCount, saved.dailyCount);
    expect(reopenedSettings.weeklyCount, saved.weeklyCount);
    expect(reopenedSettings.monthlyCount, saved.monthlyCount);
  });

  test('SYS-027 replaying local backup settings keeps one identical SQLite postimage',
      () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    await LocalDatabaseService.resetForTesting();
    final directory =
        await Directory.systemTemp.createTemp('m03-local-backup-replay-');
    addTearDown(() async {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    });
    final file = File('${directory.path}/settings.sqlite');
    final database = VentioDriftDatabase(NativeDatabase(file));
    await database.initializeFoundation();
    await BusinessSqliteStore.markFreshInstallValidated(database);
    await SyncSqliteStore.markSyncMigrationCompleted(database);
    await LocalDatabaseService.useSqliteDatabaseForTesting(database);
    const settings = LocalAutoBackupSettings(
      enabled: true,
      locationPath: '/m03-fixture/replay-backups',
      dailyCount: 12,
      weeklyCount: 6,
      monthlyCount: 2,
    );

    await LocalAutoBackupService.saveSettings(settings);
    final beforeReplay = await database.customSelect('''
      SELECT key, value FROM settings
       WHERE key IN (
         'local_auto_backup_enabled_v1',
         'local_auto_backup_location_v1',
         'local_auto_backup_daily_count_v1',
         'local_auto_backup_weekly_count_v1',
         'local_auto_backup_monthly_count_v1'
       ) ORDER BY key
    ''').get();
    await LocalAutoBackupService.saveSettings(settings);
    final afterReplay = await database.customSelect('''
      SELECT key, value FROM settings
       WHERE key IN (
         'local_auto_backup_enabled_v1',
         'local_auto_backup_location_v1',
         'local_auto_backup_daily_count_v1',
         'local_auto_backup_weekly_count_v1',
         'local_auto_backup_monthly_count_v1'
       ) ORDER BY key
    ''').get();

    expect(beforeReplay, hasLength(5));
    expect(afterReplay, hasLength(5));
    expect(afterReplay.map((row) => row.data),
        beforeReplay.map((row) => row.data));
    final loaded = await LocalAutoBackupService.loadSettings();
    expect(loaded.enabled, settings.enabled);
    expect(loaded.locationPath, settings.locationPath);
    expect(loaded.dailyCount, settings.dailyCount);
    expect(loaded.weeklyCount, settings.weeklyCount);
    expect(loaded.monthlyCount, settings.monthlyCount);
  });
}
