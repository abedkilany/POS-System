import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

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

Future<int> _syncEventCount() async => (await SqliteMigrationManager.database!
        .customSelect('SELECT COUNT(*) AS count FROM sync_events')
        .getSingle())
    .read<int>('count');

Future<int> _pendingSyncChangeCount() async =>
    (await SqliteMigrationManager.database!
            .customSelect('SELECT COUNT(*) AS count FROM pending_sync_changes')
            .getSingle())
        .read<int>('count');

Future<int> _syncQueueCount() async => (await SqliteMigrationManager.database!
        .customSelect('SELECT COUNT(*) AS count FROM sync_queue')
        .getSingle())
    .read<int>('count');

Future<String> _persistedSessionValue(String key) async =>
    (await SqliteMigrationManager.database!.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle())
        .read<String>('value');

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-AUX-061-S-01 incomplete bootstrap invalidation leaves sync queues unchanged',
    () async {
      final setup = await support.readyPhase5SqliteStore();
      final ownerId = setup.security.storeOwnerUser!.id;
      await LocalDatabaseService.setString('active_user_v1', ownerId);
      await LocalDatabaseService.setString('remember_login_v1', 'true');
      final eventsBeforeRestart = await _syncEventCount();
      final pendingChangesBeforeRestart = await _pendingSyncChangeCount();
      final syncQueueBeforeRestart = await _syncQueueCount();
      final clientIdentity = setup.runtime.identity.copyWith(
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
        hostDeviceId: 'm02-w2-bootstrap-host',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(clientIdentity.toJson()),
      );
      await const DirectSyncSettings(
        apiBaseUrl: 'https://m02-w2-bootstrap.invalid',
        peerDeviceId: 'm02-w2-bootstrap-host',
        setupComplete: false,
      ).save();

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final firstStartup = AppStore();
      try {
        await firstStartup.runtime.initialize();
        expect(firstStartup.runtime.identity.isClient, isTrue);
        expect(firstStartup.security.activeUser, isNull);
        expect(firstStartup.security.rememberLogin, isFalse);
        expect(LocalDatabaseService.getString('active_user_v1'), '');
        expect(LocalDatabaseService.getString('remember_login_v1'), 'false');
        expect(await _persistedSessionValue('active_user_v1'), '');
        expect(await _persistedSessionValue('remember_login_v1'), 'false');
        expect(
          (await BusinessSqliteStore.readUsers(
            SqliteMigrationManager.database!,
          )).any((user) => user.id == ownerId),
          isTrue,
        );
        expect(await _syncEventCount(), eventsBeforeRestart);
        expect(await _pendingSyncChangeCount(), pendingChangesBeforeRestart);
        expect(await _syncQueueCount(), syncQueueBeforeRestart);
      } finally {
        await firstStartup.runtime.prepareForShutdown();
        firstStartup.dispose();
      }

      await LocalDatabaseService.resetForTesting();
      await _reopenValidatedSqlite();
      final replayedStartup = AppStore();
      try {
        await replayedStartup.runtime.initialize();
        expect(replayedStartup.runtime.identity.isClient, isTrue);
        expect(replayedStartup.security.activeUser, isNull);
        expect(replayedStartup.security.rememberLogin, isFalse);
        expect(LocalDatabaseService.getString('active_user_v1'), '');
        expect(LocalDatabaseService.getString('remember_login_v1'), 'false');
        expect(await _persistedSessionValue('active_user_v1'), '');
        expect(await _persistedSessionValue('remember_login_v1'), 'false');
        expect(await _syncEventCount(), eventsBeforeRestart);
        expect(await _pendingSyncChangeCount(), pendingChangesBeforeRestart);
        expect(await _syncQueueCount(), syncQueueBeforeRestart);
        expect(
          (await BusinessSqliteStore.readUsers(
            SqliteMigrationManager.database!,
          )).where((user) => user.id == ownerId),
          hasLength(1),
        );
      } finally {
        await replayedStartup.runtime.prepareForShutdown();
        replayedStartup.dispose();
      }
    },
  );

  test(
    'AUD-T01C-M02-W2-AUX-061 concurrent incomplete-bootstrap startups clear one session',
    () async {
      final setup = await support.readyPhase5SqliteStore();
      final ownerId = setup.security.storeOwnerUser!.id;
      await LocalDatabaseService.setString('active_user_v1', ownerId);
      await LocalDatabaseService.setString('remember_login_v1', 'true');
      final eventsBeforeRestart = await _syncEventCount();
      final pendingChangesBeforeRestart = await _pendingSyncChangeCount();
      final clientIdentity = setup.runtime.identity.copyWith(
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
        hostDeviceId: 'm02-w2-bootstrap-host',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(clientIdentity.toJson()),
      );
      await const DirectSyncSettings(
        apiBaseUrl: 'https://m02-w2-bootstrap.invalid',
        peerDeviceId: 'm02-w2-bootstrap-host',
        setupComplete: false,
      ).save();

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final firstStartup = AppStore();
      final secondStartup = AppStore();
      try {
        await Future.wait<void>(<Future<void>>[
          firstStartup.runtime.initialize(),
          secondStartup.runtime.initialize(),
        ]);
        for (final store in <AppStore>[firstStartup, secondStartup]) {
          expect(store.runtime.identity.isClient, isTrue);
          expect(store.security.activeUser, isNull);
          expect(store.security.rememberLogin, isFalse);
        }
        expect(LocalDatabaseService.getString('active_user_v1'), '');
        expect(LocalDatabaseService.getString('remember_login_v1'), 'false');
        expect(await _persistedSessionValue('active_user_v1'), '');
        expect(await _persistedSessionValue('remember_login_v1'), 'false');
        expect(await _syncEventCount(), eventsBeforeRestart);
        expect(await _pendingSyncChangeCount(), pendingChangesBeforeRestart);
        expect(
          (await BusinessSqliteStore.readUsers(
            SqliteMigrationManager.database!,
          )).where((user) => user.id == ownerId),
          hasLength(1),
        );
      } finally {
        await firstStartup.runtime.prepareForShutdown();
        await secondStartup.runtime.prepareForShutdown();
        firstStartup.dispose();
        secondStartup.dispose();
      }
    },
  );

  test(
    'AUD-T01C-M02-W2-AUX-061-FA-01 failed session invalidation leaves durable flags split',
    () async {
      final setup = await support.readyPhase5SqliteStore();
      final ownerId = setup.security.storeOwnerUser!.id;
      await LocalDatabaseService.setString('active_user_v1', ownerId);
      await LocalDatabaseService.setString('remember_login_v1', 'true');
      final eventsBeforeRestart = await _syncEventCount();
      final pendingChangesBeforeRestart = await _pendingSyncChangeCount();
      final syncQueueBeforeRestart = await _syncQueueCount();
      final clientIdentity = setup.runtime.identity.copyWith(
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
        hostDeviceId: 'm02-w2-bootstrap-host',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(clientIdentity.toJson()),
      );
      await const DirectSyncSettings(
        apiBaseUrl: 'https://m02-w2-bootstrap.invalid',
        peerDeviceId: 'm02-w2-bootstrap-host',
        setupComplete: false,
      ).save();

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TRIGGER w2_reject_remember_login_clear
        BEFORE INSERT ON settings
        WHEN NEW.key = 'remember_login_v1'
        BEGIN
          SELECT RAISE(ABORT, 'injected remember-login clear failure');
        END
      ''');
      final startup = AppStore();
      try {
        await expectLater(startup.runtime.initialize(), throwsA(anything));
        expect(startup.security.activeUser, isNull);
        expect(startup.security.rememberLogin, isFalse);
        final persistedActiveUser = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'active_user_v1'",
        ).getSingle();
        final persistedRememberLogin = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'remember_login_v1'",
        ).getSingle();
        expect(persistedActiveUser.read<String>('value'), '');
        expect(persistedRememberLogin.read<String>('value'), 'true');
        final mirroredActiveUser = await db.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'active_user_v1'",
        ).getSingle();
        final mirroredRememberLogin = await db.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'remember_login_v1'",
        ).getSingle();
        expect(mirroredActiveUser.read<String>('value'), '');
        expect(mirroredRememberLogin.read<String>('value'), 'true');
        expect(await _syncEventCount(), eventsBeforeRestart);
        expect(await _pendingSyncChangeCount(), pendingChangesBeforeRestart);
        expect(await _syncQueueCount(), syncQueueBeforeRestart);
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_remember_login_clear',
        );
        startup.dispose();
      }
    },
  );
}
