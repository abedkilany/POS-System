import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';

Future<int> _rowCount(String table) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS count FROM $table',
  ).get();
  return rows.single.data['count'] as int;
}

Future<String?> _durableLocalValue(String key) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).get();
  return rows.isEmpty ? null : rows.single.data['value'] as String?;
}

Future<void> _openFreshLocalDatabase() async {
  SharedPreferences.setMockInitialValues(const <String, Object>{});
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final secureStorage = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
    switch (call.method) {
      case 'read':
        return secureStorage[call.arguments['key'] as String];
      case 'write':
        secureStorage[call.arguments['key'] as String] =
            call.arguments['value'] as String? ?? '';
        return null;
      case 'delete':
        secureStorage.remove(call.arguments['key'] as String);
        return null;
      case 'containsKey':
        return secureStorage.containsKey(call.arguments['key'] as String);
      case 'readAll':
        return secureStorage;
      case 'deleteAll':
        secureStorage.clear();
        return null;
    }
    return null;
  });
  LocalDatabaseService.clearInMemoryStoreForTesting();
  await LocalDatabaseService.resetForTesting();
  await SqliteMigrationManager.initializeFreshSqlite();
  final database = SqliteMigrationManager.database!;
  await LocalDatabaseService.useSqliteDatabaseForTesting(database);
  await LocalDatabaseService.initialize();
  await database.initializeFoundation();
}

Future<VentioDriftDatabase> _openFreshFileDatabase(
  File file,
  Map<String, String> secureStorage,
) async {
  SharedPreferences.setMockInitialValues(const <String, Object>{});
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
    switch (call.method) {
      case 'read':
        return secureStorage[call.arguments['key'] as String];
      case 'write':
        secureStorage[call.arguments['key'] as String] =
            call.arguments['value'] as String? ?? '';
        return null;
      case 'delete':
        secureStorage.remove(call.arguments['key'] as String);
        return null;
      case 'containsKey':
        return secureStorage.containsKey(call.arguments['key'] as String);
      case 'readAll':
        return secureStorage;
      case 'deleteAll':
        secureStorage.clear();
        return null;
    }
    return null;
  });
  LocalDatabaseService.clearInMemoryStoreForTesting();
  await LocalDatabaseService.resetForTesting();
  final database = VentioDriftDatabase(NativeDatabase(file));
  await database.initializeFoundation();
  await BusinessSqliteStore.markFreshInstallValidated(database);
  await SyncSqliteStore.markSyncMigrationCompleted(database);
  SqliteMigrationManager.attachDatabaseOverride(database);
  await LocalDatabaseService.useSqliteDatabaseForTesting(database);
  await LocalDatabaseService.initialize();
  return database;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R18-W1-SEC-001-RI-01 setup request replay survives file-backed SQLite reopen',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('t01c_sec001_replay_');
      final file = File('${directory.path}/setup-replay.sqlite');
      final secureStorage = <String, String>{};
      var database = await _openFreshFileDatabase(file, secureStorage);
      var store = AppStore();
      await store.runtime.initialize();
      addTearDown(() async {
        await store.runtime.prepareForShutdown();
        store.dispose();
        await LocalDatabaseService.resetForTesting();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      const requestId = 'AUD-T01C-R18-W1-SEC-001-STABLE-REPLAY';
      const fullName = 'R18 W1 Replay Administrator';
      const username = 'r18_w1_replay_admin';
      const password = 'R18W1ReplayPass123';
      await store.security.completeInitialAdminSetup(
        fullName: fullName,
        username: username,
        password: password,
        requestId: requestId,
      );
      final identity = store.runtime.identity.toJson();
      final userRows = (await BusinessSqliteStore.readUsers(database))
          .map((user) => user.toJson())
          .toList();
      final roleRows = (await BusinessSqliteStore.readRoles(database))
          .map((role) => role.toJson())
          .toList();
      final queue = await SyncSqliteStore.readSyncQueueJson(database);
      final changes = await SyncSqliteStore.readSyncChangesJson(database);
      final eventCount = (await database.customSelect(
        'SELECT COUNT(*) AS count FROM sync_events',
      ).getSingle()).read<int>('count');
      final sessionId = LocalDatabaseService.getString('active_user_v1');
      final receiptRows = await database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[
          Variable<String>(
            'initial_admin_setup_receipt_v1_${sha256.convert(utf8.encode(requestId))}',
          ),
        ],
      ).get();
      final receipt = receiptRows.single.data['value'];
      expect(receipt, isNotNull);

      await store.runtime.prepareForShutdown();
      store.dispose();
      await LocalDatabaseService.resetForTesting();
      database = await _openFreshFileDatabase(file, secureStorage);
      store = AppStore();
      await store.runtime.initialize();
      await store.security.completeInitialAdminSetup(
        fullName: fullName,
        username: username,
        password: password,
        requestId: requestId,
      );

      expect(store.runtime.identity.toJson(), identity);
      expect(
        (await BusinessSqliteStore.readUsers(database))
            .map((user) => user.toJson())
            .toList(),
        userRows,
      );
      expect(
        (await BusinessSqliteStore.readRoles(database))
            .map((role) => role.toJson())
            .toList(),
        roleRows,
      );
      expect(await SyncSqliteStore.readSyncQueueJson(database), queue);
      expect(await SyncSqliteStore.readSyncChangesJson(database), changes);
      expect(
        (await database.customSelect(
          'SELECT COUNT(*) AS count FROM sync_events',
        ).getSingle()).read<int>('count'),
        eventCount,
      );
      expect(LocalDatabaseService.getString('active_user_v1'), sessionId);
      await expectLater(
        store.security.completeInitialAdminSetup(
          fullName: fullName,
          username: 'different_admin',
          password: password,
          requestId: requestId,
        ),
        throwsStateError,
      );
    },
  );

  test(
    'AUD-T01C-R18-A03-SET-001 setup replays locally without syncing device identity',
    () async {
      await _openFreshLocalDatabase();
      final database = SqliteMigrationManager.database!;
      var store = AppStore();
      try {
        await store.runtime.initialize();
        const requestId = 'AUD-T01C-R18-A03-SET-001-REPLAY';
        const name = 'R18 A03 First Administrator';
        const username = 'r18_a03_admin';
        const password = 'R18A03AdminPass123';

        await store.security.completeInitialAdminSetup(
          fullName: name,
          username: username,
          password: password,
          requestId: requestId,
        );
        final identity = store.runtime.identity.toJson();
        final users = (await BusinessSqliteStore.readUsers(database))
            .map((user) => user.toJson())
            .toList();
        final roles = (await BusinessSqliteStore.readRoles(database))
            .map((role) => role.toJson())
            .toList();
        final queue = await SyncSqliteStore.readSyncQueueJson(database);
        final changes = await SyncSqliteStore.readSyncChangesJson(database);
        final events = await database.customSelect(
          'SELECT entity_type, entity_id, payload_json FROM sync_events ORDER BY id',
        ).get();
        expect(
          events.where((row) => row.data['entity_type'] == 'app_identity'),
          isEmpty,
        );
        expect(
          events.where((row) =>
              row.data['entity_type'] == 'app_user' ||
              row.data['entity_type'] == 'user'),
          isEmpty,
        );
        expect(
          events.map((row) => row.data['payload_json'].toString()).join(' '),
          isNot(contains(password)),
        );
        expect(identity['deviceRole'], 'host');

        await store.runtime.prepareForShutdown();
        store.dispose();
        store = AppStore();
        await store.runtime.initialize();
        await store.security.completeInitialAdminSetup(
          fullName: name,
          username: username,
          password: password,
          requestId: requestId,
        );

        expect(store.runtime.identity.toJson(), identity);
        expect(
          (await BusinessSqliteStore.readUsers(database))
              .map((user) => user.toJson())
              .toList(),
          users,
        );
        expect(
          (await BusinessSqliteStore.readRoles(database))
              .map((role) => role.toJson())
              .toList(),
          roles,
        );
        expect(await SyncSqliteStore.readSyncQueueJson(database), queue);
        expect(await SyncSqliteStore.readSyncChangesJson(database), changes);
        expect(await _rowCount('sync_events'), events.length);
        await expectLater(
          store.security.completeInitialAdminSetup(
            fullName: name,
            username: 'different_admin',
            password: password,
            requestId: requestId,
          ),
          throwsStateError,
        );
      } finally {
        await store.runtime.prepareForShutdown();
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
      }
    },
  );

  test(
    'AUD-T01C-R18-A03-SEC-001 failed bootstrap rolls back and retry commits once',
    () async {
      await _openFreshLocalDatabase();
      final database = SqliteMigrationManager.database!;
      final store = AppStore();
      try {
        await store.runtime.initialize();
        final identityBefore = store.runtime.identity.toJson();
        final durableIdentityBefore =
            LocalDatabaseService.getString('app_identity_v1');
        final sqliteIdentityBefore = await _durableLocalValue('app_identity_v1');
        final transportBefore = LocalDatabaseService.getString(
          'host_authoritative_sync_device_state_v1',
        );
        final usersBefore = await BusinessSqliteStore.readUsers(database);
        final rolesBefore = await BusinessSqliteStore.readRoles(database);
        final queueBefore = await SyncSqliteStore.readSyncQueueJson(database);
        final eventsBefore = await _rowCount('sync_events');
        final sessionBefore = LocalDatabaseService.getString('active_user_v1');

        await database.customStatement('''
          CREATE TEMP TRIGGER r18_a03_reject_bootstrap_user
          BEFORE INSERT ON app_users
          WHEN NEW.username = 'r18_a03_admin'
          BEGIN SELECT RAISE(ABORT, 'R18 late bootstrap user failure'); END
        ''');
        try {
          await expectLater(
            store.security.completeInitialAdminSetup(
              fullName: 'R18 A03 Administrator',
              username: 'r18_a03_admin',
              password: 'R18A03AdminPass123',
              requestId: 'AUD-T01C-R18-A03-SEC-001-FA',
            ),
            throwsA(predicate<Object>((error) =>
                error.toString().contains('R18 late bootstrap user failure'))),
          );
        } finally {
          await database.customStatement(
            'DROP TRIGGER IF EXISTS r18_a03_reject_bootstrap_user',
          );
        }

        expect(store.runtime.identity.toJson(), identityBefore);
        expect(
          LocalDatabaseService.getString('app_identity_v1'),
          durableIdentityBefore,
        );
        expect(await _durableLocalValue('app_identity_v1'), sqliteIdentityBefore);
        expect(
          LocalDatabaseService.getString('host_authoritative_sync_device_state_v1'),
          transportBefore,
        );
        expect(await BusinessSqliteStore.readUsers(database), usersBefore);
        expect(await BusinessSqliteStore.readRoles(database), rolesBefore);
        expect(await SyncSqliteStore.readSyncQueueJson(database), queueBefore);
        expect(await _rowCount('sync_events'), eventsBefore);
        expect(LocalDatabaseService.getString('active_user_v1'), sessionBefore);

        await store.security.completeInitialAdminSetup(
          fullName: 'R18 A03 Administrator',
          username: 'r18_a03_admin',
          password: 'R18A03AdminPass123',
          requestId: 'AUD-T01C-R18-A03-SEC-001-FA',
        );
        expect(await BusinessSqliteStore.readUsers(database), hasLength(1));
        expect(
          (await BusinessSqliteStore.readRoles(database))
              .where((role) => role.id == 'admin'),
          hasLength(1),
        );
        expect(store.security.activeUser?.username, 'r18_a03_admin');
      } finally {
        await store.runtime.prepareForShutdown();
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
      }
    },
  );

  test('AUD-T01C-R18-A03-SET-009 device name write failure keeps preimages',
      () async {
    await _openFreshLocalDatabase();
    final database = SqliteMigrationManager.database!;
    final store = AppStore();
    try {
      await store.runtime.initialize();
      await store.security.completeInitialAdminSetup(
        fullName: 'R18 A03 Administrator',
        username: 'r18_a03_admin',
        password: 'R18A03AdminPass123',
        requestId: 'AUD-T01C-R18-A03-SET-009-ADMIN',
      );
      final before = store.runtime.identity.toJson();
      final cachedIdentity = LocalDatabaseService.getString('app_identity_v1');
      final durableIdentity = await _durableLocalValue('app_identity_v1');
      final queue = await SyncSqliteStore.readSyncQueueJson(database);
      final changes = await SyncSqliteStore.readSyncChangesJson(database);
      final identityChangeCountBefore = changes
          .where((change) => change['entityType'] == 'app_identity')
          .length;
      final events = await _rowCount('sync_events');
      final identityEventsBefore = await database.customSelect(
        "SELECT COUNT(*) AS count FROM sync_events WHERE entity_type = 'app_identity' AND entity_id = ?",
        variables: <Variable<Object>>[
          Variable<String>(store.sync.deviceId),
        ],
      ).getSingle();
      final pending = await _rowCount('pending_sync_changes');
      final state = LocalDatabaseService.getString(
        'host_authoritative_sync_device_state_v1',
      );
      final session = LocalDatabaseService.getString('active_user_v1');

      await database.customStatement('''
        CREATE TEMP TRIGGER r18_a03_reject_device_name
        BEFORE INSERT ON settings
        WHEN NEW.key = 'app_identity_v1'
        BEGIN SELECT RAISE(ABORT, 'R18 device name write failure'); END
      ''');
      try {
        await expectLater(
          store.runtime.updateDeviceName('R18 attempted device name'),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('R18 device name write failure'))),
        );
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS r18_a03_reject_device_name',
        );
      }

      expect(store.runtime.identity.toJson(), before);
      expect(LocalDatabaseService.getString('app_identity_v1'), cachedIdentity);
      expect(await _durableLocalValue('app_identity_v1'), durableIdentity);
      expect(await SyncSqliteStore.readSyncQueueJson(database), queue);
      expect(await SyncSqliteStore.readSyncChangesJson(database), changes);
      expect(await _rowCount('sync_events'), events);
      expect(await _rowCount('pending_sync_changes'), pending);
      expect(
        LocalDatabaseService.getString('host_authoritative_sync_device_state_v1'),
        state,
      );

      await database.customStatement('''
        CREATE TEMP TRIGGER r18_a03_reject_device_name_outbox
        BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'app_identity'
        BEGIN SELECT RAISE(ABORT, 'R18 device name outbox failure'); END
      ''');
      try {
        await expectLater(
          store.runtime.updateDeviceName('R18 outbox failure name'),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('R18 device name outbox failure'))),
        );
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS r18_a03_reject_device_name_outbox',
        );
      }
      expect(store.runtime.identity.toJson(), before);
      expect(LocalDatabaseService.getString('app_identity_v1'), cachedIdentity);
      expect(await _durableLocalValue('app_identity_v1'), durableIdentity);
      expect(await SyncSqliteStore.readSyncQueueJson(database), queue);
      expect(await SyncSqliteStore.readSyncChangesJson(database), changes);
      expect(await _rowCount('sync_events'), events);
      expect(await _rowCount('pending_sync_changes'), pending);
      expect(
        LocalDatabaseService.getString('host_authoritative_sync_device_state_v1'),
        state,
      );
      expect(LocalDatabaseService.getString('active_user_v1'), session);

      await store.runtime.updateDeviceName('R18 committed device name');
      expect(store.runtime.identity.deviceName, 'R18 committed device name');
      final committed = jsonDecode(
        (await _durableLocalValue('app_identity_v1'))!,
      ) as Map<String, dynamic>;
      expect(committed['deviceName'], 'R18 committed device name');
      expect(LocalDatabaseService.getString('active_user_v1'), session);
      expect(
        LocalDatabaseService.getString('host_authoritative_sync_device_state_v1'),
        state,
      );
      final committedChanges = await SyncSqliteStore.readSyncChangesJson(database);
      final identityChanges = committedChanges
          .where((change) =>
              change['entityType'] == 'app_identity' &&
              change['entityId'] == store.sync.deviceId)
          .toList(growable: false);
      expect(identityChanges, hasLength(identityChangeCountBefore + 1));
      expect(
        (identityChanges.last['payload'] as Map<String, dynamic>)['deviceName'],
        'R18 committed device name',
      );
      final committedEvents = await database.customSelect(
        "SELECT id, payload_json FROM sync_events WHERE entity_type = 'app_identity' AND entity_id = ? ORDER BY sequence",
        variables: <Variable<Object>>[
          Variable<String>(store.sync.deviceId),
        ],
      ).get();
      expect(
        committedEvents,
        hasLength(identityEventsBefore.read<int>('count') + 1),
      );
      expect(await _rowCount('sync_events'), events + 1);
      expect(
        committedEvents.last.read<String>('id'),
        identityChanges.last['id'],
      );
      expect(
        (jsonDecode(committedEvents.last.read<String>('payload_json'))
            as Map<String, dynamic>)['deviceName'],
        'R18 committed device name',
      );
      final committedQueue = await SyncSqliteStore.readSyncQueueJson(database);
      expect(committedQueue, hasLength(queue.length + 1));
      final matchingQueue = committedQueue
          .where((item) => item['changeId'] == identityChanges.last['id'])
          .toList(growable: false);
      expect(
        matchingQueue,
        hasLength(1),
      );
    } finally {
      await store.runtime.prepareForShutdown();
      store.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
    }
  });
}
