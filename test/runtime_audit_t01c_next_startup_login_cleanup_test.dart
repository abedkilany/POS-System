import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _reopenValidatedSqlite() async {
  final status =
      await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  expect(status.sqliteFoundationReady, isTrue);
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('R18-A05 AUX-061 late startup flag failure preserves both prior values',
      () async {
    final initialStore = await support.readyPhase5SqliteStore();
    final ownerId = initialStore.security.activeUser!.id;
    expect(initialStore.security.rememberLogin, isTrue);
    final incompleteClient = initialStore.runtime.identity.copyWith(
      deviceRole: DeviceRole.client,
      syncMode: SyncMode.directConnected,
      activeSyncTransport: 'direct',
      hostDeviceId: 'r18-incomplete-host',
    );
    await LocalDatabaseService.setString(
      'app_identity_v1',
      jsonEncode(incompleteClient.toJson()),
    );
    await const DirectSyncSettings(
      apiBaseUrl: 'https://r18.example.invalid',
      peerDeviceId: 'r18-incomplete-host',
      setupComplete: false,
    ).save();
    await LocalDatabaseService.flushPendingWrites();
    await support.shutdownPhase5SqliteStoreForTesting();
    await _reopenValidatedSqlite();

    final database = SqliteMigrationManager.database!;
    await database.customStatement('''
      CREATE TRIGGER r18_aux061_reject_remember_clear
      BEFORE INSERT ON settings
      WHEN NEW.key = 'remember_login_v1' AND NEW.value = 'false'
      BEGIN
        SELECT RAISE(ABORT, 'injected late remembered-login write failure');
      END
    ''');

    final failedStartup = AppStore();
    try {
      await expectLater(failedStartup.runtime.initialize(),
          throwsA(predicate<Object>((error) => error.toString().contains('injected late remembered-login write failure'))));
      expect(failedStartup.security.activeUser?.id, ownerId);
      expect(failedStartup.security.rememberLogin, isTrue);
    } finally {
      await database.customStatement(
        'DROP TRIGGER IF EXISTS r18_aux061_reject_remember_clear',
      );
      failedStartup.dispose();
    }

    Future<String?> setting(String key) async => (await database.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: <Variable<Object>>[Variable<String>(key)],
        ).getSingle())
            .read<String>('value');

    // A late second-key failure must preserve the active-user preimage too.
    expect(await setting('active_user_v1'), ownerId);
    expect(await setting('remember_login_v1'), 'true');

    await support.shutdownPhase5SqliteStoreForTesting();
    await _reopenValidatedSqlite();
    final reopenedDatabase = SqliteMigrationManager.database!;
    Future<String?> reopenedSetting(String key) async =>
        (await reopenedDatabase.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: <Variable<Object>>[Variable<String>(key)],
        ).getSingle())
            .read<String>('value');
    expect(await reopenedSetting('active_user_v1'), ownerId);
    expect(await reopenedSetting('remember_login_v1'), 'true');

    final retry = AppStore();
    try {
      await retry.runtime.initialize();
      expect(retry.security.activeUser, isNull);
      expect(retry.security.rememberLogin, isFalse);
      expect(await reopenedSetting('active_user_v1'), '');
      expect(await reopenedSetting('remember_login_v1'), 'false');
    } finally {
      await retry.runtime.prepareForShutdown();
      retry.dispose();
      await LocalDatabaseService.resetForTesting();
    }
  });
}
