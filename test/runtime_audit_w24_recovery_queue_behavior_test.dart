import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/sync_queue_recovery_service.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service_io.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/sync_queue_item.dart';

const _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
final _secureStorageValues = <String, String>{};

class _W24Fixture {
  _W24Fixture(this.directory, this.store) : _activeStores = <AppStore>[store];

  final Directory directory;
  final List<AppStore> _activeStores;
  AppStore store;
  String get databasePath =>
      '${directory.path}${Platform.pathSeparator}w24.sqlite';

  Future<AppStore> reopen() async {
    await _releaseStore(store);
    await SqliteMigrationManager.shutdown();
    await LocalDatabaseService.resetForTesting();
    final database = VentioDriftDatabase(
      NativeDatabase.createInBackground(File(databasePath)),
    );
    await database.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(database);
    await LocalDatabaseService.initialize();
    store = AppStore();
    await store.runtime.initialize();
    _activeStores.add(store);
    return store;
  }

  Future<void> close() async {
    try {
      for (final current in List<AppStore>.from(_activeStores)) {
        await _releaseStore(current);
      }
    } finally {
      await SqliteMigrationManager.shutdown();
      await LocalDatabaseService.resetForTesting();
      _secureStorageValues.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
      await directory.delete(recursive: true);
    }
  }

  Future<void> _releaseStore(AppStore current) async {
    if (!_activeStores.remove(current)) return;
    try {
      await current.runtime.prepareForShutdown();
    } finally {
      current.dispose();
    }
  }
}

Future<_W24Fixture> _readyW24Store({
  DeviceRole role = DeviceRole.host,
  SyncMode syncMode = SyncMode.localOnly,
}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(const <String, Object>{});
  _secureStorageValues.clear();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_secureStorageChannel, (call) async {
    switch (call.method) {
      case 'read':
        return _secureStorageValues[call.arguments['key'] as String];
      case 'write':
        _secureStorageValues[call.arguments['key'] as String] =
            call.arguments['value'] as String? ?? '';
        return null;
      case 'delete':
        _secureStorageValues.remove(call.arguments['key'] as String);
        return null;
      case 'containsKey':
        return _secureStorageValues.containsKey(call.arguments['key'] as String);
      case 'readAll':
        return _secureStorageValues;
      case 'deleteAll':
        _secureStorageValues.clear();
        return null;
      default:
        return null;
    }
  });

  await LocalDatabaseService.resetForTesting();
  final directory = await Directory.systemTemp.createTemp('ventio_w24_');
  final database = VentioDriftDatabase(
    NativeDatabase.createInBackground(
      File('${directory.path}${Platform.pathSeparator}w24.sqlite'),
    ),
  );
  await database.initializeFoundation();
  await BusinessSqliteStore.markFreshInstallValidated(database);
  await SyncSqliteStore.markSyncMigrationCompleted(database);
  await LocalDatabaseService.useSqliteDatabaseForTesting(database);
  await LocalDatabaseService.initialize();

  final store = AppStore();
  await store.runtime.initialize();
  await store.security.recoverOnlineStoreOwnerIdentity(
    storeId: 'ST-W24TEST',
    branchId: 'BR-W24TEST',
    storeName: 'W24 Isolated Store',
    username: 'admin',
    password: 'AdminPass123',
    hostDeviceId: role == DeviceRole.client ? 'W24-HOST' : null,
    deviceRole: role,
    syncMode: syncMode,
  );
  return _W24Fixture(directory, store);
}

Future<void> _authorize(AppStore store, String action) async {
  expect(
    await store.security.authorizeSensitiveAction(
      action: action,
      password: 'AdminPass123',
    ),
    isTrue,
  );
}

Product _w24Product({String name = 'Recovered coffee'}) => Product(
      id: 'w24-product',
      code: 'W24-COFFEE',
      name: name,
      price: 12,
      cost: 7,
      stock: 3,
      category: 'W24 fixtures',
    );

Product _w24ProductWithId(String id) => Product(
      id: id,
      code: id.toUpperCase(),
      name: 'Sync item $id',
      price: 8,
      cost: 4,
      stock: 1,
      category: 'W24 fixtures',
    );

void main() {
  group('T01c W24 recovery and sync queue behavior', () {
    test('export permission is denied without an active authorized session',
        () async {
      final store = AppStore();
      addTearDown(store.dispose);
      await expectLater(
        store.recovery.exportBackupJson(),
        throwsA(isA<StateError>()),
      );
    });

    test('concurrent backup exports contain the same isolated saved product and survive file reopen',
        () async {
      // AUD-T01C-W24-001: isolated backup read, concurrent export, file reopen.
      final fixture = await _readyW24Store();
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product());

      final exports = await Future.wait(<Future<String>>[
        store.recovery.exportBackupJson(),
        store.recovery.exportBackupJson(),
      ]);
      final first = jsonDecode(exports[0]) as Map<String, dynamic>;
      final second = jsonDecode(exports[1]) as Map<String, dynamic>;
      expect((first['products'] as List<dynamic>).length, 1);
      expect(first['products'], equals(second['products']));
      expect((first['products'] as List<dynamic>).single['name'],
          'Recovered coffee');

      final reopened = await fixture.reopen();
      final afterReopen = jsonDecode(
        await reopened.recovery.exportBackupJson(),
      ) as Map<String, dynamic>;
      expect((afterReopen['products'] as List<dynamic>).single['name'],
          'Recovered coffee');
    });

    test('backup restore requires fresh sensitive authorization and preserves current data on denial',
        () async {
      // AUD-T01C-W24-RESTORE-AUTH: authorization rejection leaves the isolated product.
      final fixture = await _readyW24Store();
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product(name: 'Current'));

      await expectLater(
        store.recovery.importBackupJson('{"products":[]}'),
        throwsA(isA<SensitiveActionAuthRequiredException>()),
      );
      expect(store.catalog.products.single.name, 'Current');
    });

    test('selected products restore replaces only the requested section and persists after reopen',
        () async {
      // AUD-T01C-W24-003: partial restore and durable local result.
      final fixture = await _readyW24Store();
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product(name: 'Backup value'));
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: 'w24-customer',
          name: 'Current customer',
          phone: '',
          address: '',
        ),
      );
      final exported = jsonDecode(await store.recovery.exportBackupJson())
          as Map<String, dynamic>;
      final identityBeforeImport = store.runtime.identity;
      exported['storeId'] = 'ST-FOREIGN01';
      exported['branchId'] = 'BR-FOREIGN01';
      expect(exported['appIdentity'], isA<Map>());
      final foreignIdentity =
          Map<String, dynamic>.from(exported['appIdentity'] as Map)
            ..['storeId'] = 'ST-FOREIGN01'
            ..['branchId'] = 'BR-FOREIGN01'
            ..['deviceId'] = 'W24-FOREIGN-DEVICE';
      exported['appIdentity'] = foreignIdentity;
      final backup = jsonEncode(exported);
      await store.catalog.addOrUpdateProduct(_w24Product(name: 'Live value'));
      await _authorize(store, SensitiveAction.backupRestore);

      await store.recovery.importBackupJson(
        backup,
        selectedSectionIds: <String>{'products', 'appIdentity'},
      );

      expect(store.catalog.products.single.name, 'Backup value');
      expect(store.runtime.identity.storeId, identityBeforeImport.storeId);
      expect(store.runtime.identity.branchId, identityBeforeImport.branchId);
      expect(store.runtime.identity.deviceId, identityBeforeImport.deviceId);
      expect(
        store.commerce.customers
            .singleWhere((customer) => customer.id == 'w24-customer')
            .name,
        'Current customer',
      );
      final reopened = await fixture.reopen();
      expect(reopened.catalog.products.single.name, 'Backup value');
      expect(reopened.runtime.identity.storeId, identityBeforeImport.storeId);
      expect(reopened.runtime.identity.branchId, identityBeforeImport.branchId);
      expect(reopened.runtime.identity.deviceId, identityBeforeImport.deviceId);
      expect(
        reopened.commerce.customers
            .singleWhere((customer) => customer.id == 'w24-customer')
            .name,
        'Current customer',
      );
    });

    test('malformed backup merge throws without altering the saved product',
        () async {
      // AUD-T01C-W24-004: malformed input fails before local mutation.
      final fixture = await _readyW24Store();
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product(name: 'Keep this'));

      await expectLater(
        store.recovery.mergeBackupJson('{bad-json'),
        throwsFormatException,
      );
      expect(store.catalog.products.single.name, 'Keep this');
    });

    test('newer backup merge is concurrency-safe for duplicate IDs and durable across reopen',
        () async {
      // AUD-T01C-W24-010: concurrent merge, local domain reconciliation, reopen.
      final fixture = await _readyW24Store();
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product(name: 'Current'));
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: 'w24-merge-customer',
          name: 'Current customer',
          phone: '',
          address: '',
        ),
      );
      final decoded = jsonDecode(await store.recovery.exportBackupJson())
          as Map<String, dynamic>;
      (decoded['products'] as List<dynamic>).single['name'] = 'Incoming newer';
      (decoded['products'] as List<dynamic>).single['updatedAt'] =
          DateTime.utc(2035).toIso8601String();
      final incoming = jsonEncode(decoded);

      await Future.wait(<Future<void>>[
        store.recovery.mergeBackupJson(incoming),
        store.recovery.mergeBackupJson(incoming),
      ]);

      expect(store.catalog.products.length, 1);
      expect(store.catalog.products.single.name, 'Incoming newer');
      expect(
        store.commerce.customers
            .singleWhere((customer) => customer.id == 'w24-merge-customer')
            .name,
        'Current customer',
      );
      final reopened = await fixture.reopen();
      expect(reopened.catalog.products.length, 1);
      expect(reopened.catalog.products.single.name, 'Incoming newer');
    });

    test('merge persistence failure leaves the pre-merge product in SQLite after reopen',
        () async {
      // AUD-T01C-W24-011: injected SQLite failure and persisted-state recovery.
      final fixture = await _readyW24Store();
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product(name: 'Persisted before'));
      final decoded = jsonDecode(await store.recovery.exportBackupJson())
          as Map<String, dynamic>;
      (decoded['products'] as List<dynamic>).single['name'] = 'Incoming blocked';
      (decoded['products'] as List<dynamic>).single['updatedAt'] =
          DateTime.utc(2035).toIso8601String();
      final incoming = jsonEncode(decoded);
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w24_fail_product_merge
        BEFORE INSERT ON products
        WHEN NEW.id = 'w24-product'
        BEGIN SELECT RAISE(ABORT, 'W24 injected product merge failure'); END;
      ''');

      Object? failure;
      try {
        await store.recovery.mergeBackupJson(incoming);
      } catch (error) {
        failure = error;
      }
      expect(failure, isNotNull);
      await database.customStatement('DROP TRIGGER w24_fail_product_merge');

      final reopened = await fixture.reopen();
      expect(reopened.catalog.products.single.name, 'Persisted before');
    });

    test('business reset clears business and queue state locally while retaining store profile',
        () async {
      // AUD-T01C-W24-005: sensitive authorization, local scope, replay, reopen.
      final fixture = await _readyW24Store();
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product());
      final profileName = store.runtime.storeProfile.name;
      final initialSyncChanges = store.sync.changes.length;
      await expectLater(
        store.recovery.resetBusinessData(),
        throwsA(isA<SensitiveActionAuthRequiredException>()),
      );
      expect(store.catalog.products.single.name, 'Recovered coffee');
      await _authorize(store, SensitiveAction.databaseDestructive);

      await store.recovery.resetBusinessData();
      final changesAfterFirstReset = store.sync.changes.length;
      await _authorize(store, SensitiveAction.databaseDestructive);
      await store.recovery.resetBusinessData();

      expect(store.catalog.products, isEmpty);
      expect(store.recovery.hasLocalStoreData, isFalse);
      expect(store.runtime.storeProfile.name, profileName);
      expect(changesAfterFirstReset, lessThanOrEqualTo(initialSyncChanges));
      expect(store.sync.queue, isEmpty);
      final reopened = await fixture.reopen();
      expect(reopened.catalog.products, isEmpty);
      expect(reopened.runtime.storeProfile.name, profileName);
    });

    test('factory reset clears the local device and changes its identity on the isolated file',
        () async {
      // AUD-T01C-W24-006: reset authorization, local wipe and durable identity.
      final fixture = await _readyW24Store();
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product());
      final oldDeviceId = store.runtime.identity.deviceId;
      await expectLater(
        store.recovery.factoryResetLocalDevice(),
        throwsA(isA<SensitiveActionAuthRequiredException>()),
      );
      expect(store.catalog.products.single.name, 'Recovered coffee');
      expect(store.runtime.identity.deviceId, oldDeviceId);
      await _authorize(store, SensitiveAction.databaseDestructive);

      await store.recovery.factoryResetLocalDevice();

      expect(store.catalog.products, isEmpty);
      expect(store.runtime.identity.deviceId, isNot(oldDeviceId));
      expect(store.runtime.identity.deviceRole, DeviceRole.standalone);
      expect(store.runtime.identity.syncMode, SyncMode.localOnly);
      expect(store.sync.queue, isEmpty);
      final reopened = await fixture.reopen();
      expect(reopened.catalog.products, isEmpty);
      expect(reopened.runtime.identity.deviceId, isNot(oldDeviceId));
      expect(reopened.runtime.identity.deviceRole, DeviceRole.standalone);
    });

    test('checkpoint and latest-backup verification use only a temporary local directory',
        () async {
      // AUD-T01C-W24-007: file-scoped checkpoint and non-destructive drill.
      final fixture = await _readyW24Store();
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product());
      final backupPath =
          '${fixture.directory.path}${Platform.pathSeparator}backups';
      await LocalAutoBackupService.saveSettings(
        LocalAutoBackupSettings(
          enabled: true,
          locationPath: backupPath,
          dailyCount: 2,
          weeklyCount: 2,
          monthlyCount: 2,
        ),
      );

      final missing =
          await DisasterRecoveryService(store).verifyLatestBackup();
      expect(missing.ok, isFalse);
      expect(missing.message, 'No local .vtb backup file was found.');

      final created =
          await DisasterRecoveryService(store).createVerifiedCheckpoint();
      expect(created.ok, isTrue);
      expect(created.path, startsWith(backupPath));
      expect(await File(created.path).exists(), isTrue);

      final verified = await DisasterRecoveryService(store).verifyLatestBackup();
      expect(verified.ok, isTrue);
      expect(verified.path, created.path);
      expect(verified.backupVersion, greaterThan(0));

      final readiness = await DisasterRecoveryService(store).assessReadiness();
      expect(readiness.checks.keys, containsAll(<String>[
        'hostDevice',
        'healthGate',
        'recoveryKey',
        'localBackupEnabled',
        'recentBackup',
        'recentRestoreDrill',
      ]));
      expect(readiness.ready, readiness.checks.values.every((value) => value));
    });

    test('failed recovery verification does not mark the restore drill as recent',
        () async {
      // AUD-T01C-W24-014: invalid local archive remains an unsuccessful drill.
      final fixture = await _readyW24Store();
      addTearDown(fixture.close);
      final store = fixture.store;
      final backupPath =
          '${fixture.directory.path}${Platform.pathSeparator}backups';
      await LocalAutoBackupService.saveSettings(
        LocalAutoBackupSettings(
          enabled: true,
          locationPath: backupPath,
          dailyCount: 2,
          weeklyCount: 2,
          monthlyCount: 2,
        ),
      );
      final directory = Directory(backupPath);
      await directory.create(recursive: true);
      final corrupted = File(
        '${directory.path}${Platform.pathSeparator}broken.vtb',
      );
      await corrupted.writeAsBytes(<int>[0x00, 0x01, 0x02, 0x03]);

      final result = await DisasterRecoveryService(store).verifyLatestBackup();
      expect(result.ok, isFalse);
      expect(result.path, corrupted.path);
      final readiness = await DisasterRecoveryService(store).assessReadiness();
      expect(readiness.checks['recentRestoreDrill'], isFalse);
    });

    test('stale sync queue recovery is target-scoped and repeat calls do not alter fresh rows',
        () async {
      // AUD-T01C-W24-008: deterministic stale/fresh/other-target boundary.
      const service = SyncQueueRecoveryService();
      final now = DateTime.utc(2026, 1, 20, 12);
      final queue = <SyncQueueItem>[
        SyncQueueItem(
          id: 'w24-stale-host',
          changeId: 'w24-change-host',
          target: 'host',
          status: 'inProgress',
          attempts: 1,
          createdAt: now.subtract(const Duration(hours: 1)),
          updatedAt: now.subtract(const Duration(minutes: 2)),
          nextRetryAt: now.add(const Duration(minutes: 1)),
        ),
        SyncQueueItem(
          id: 'w24-fresh-host',
          changeId: 'w24-change-fresh',
          target: 'host',
          status: 'inProgress',
          attempts: 2,
          createdAt: now,
          updatedAt: now.subtract(const Duration(seconds: 10)),
        ),
        SyncQueueItem(
          id: 'w24-stale-market',
          changeId: 'w24-change-market',
          target: 'marketplace',
          status: 'inProgress',
          attempts: 3,
          createdAt: now.subtract(const Duration(hours: 1)),
          updatedAt: now.subtract(const Duration(minutes: 2)),
        ),
      ];

      expect(
        service.recoverStaleInProgress(
          queue: queue,
          now: now,
          staleAfter: const Duration(seconds: 45),
          target: 'host',
        ),
        isTrue,
      );
      expect(queue[0].status, 'pending');
      expect(queue[0].lastError,
          'Recovered stale in-progress sync item after timeout/crash.');
      expect(queue[0].nextRetryAt, isNull);
      expect(queue[1].status, 'inProgress');
      expect(queue[2].status, 'inProgress');
      final recoveredUpdatedAt = queue[0].updatedAt;
      expect(
        service.recoverStaleInProgress(
          queue: queue,
          now: now.add(const Duration(seconds: 1)),
          staleAfter: const Duration(seconds: 45),
          target: 'host',
        ),
        isFalse,
      );
      expect(queue[0].updatedAt, recoveredUpdatedAt);
    });

    test('concurrent failed-queue retries recover only the Host row once and persist',
        () async {
      // AUD-T01C-W24-015: concurrent recovery is target-scoped and replay-safe.
      final fixture = await _readyW24Store(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product());
      final change = store.sync.pendingChanges
          .singleWhere((item) => item.entityId == 'w24-product');
      final hostQueue = store.sync.queue
          .singleWhere((item) => item.changeId == change.id);
      await store.sync.markSyncQueueItemFailed(hostQueue.id, 'W24 test offline');
      final failedBeforeRetry = store.sync.queue
          .singleWhere((item) => item.id == hostQueue.id);
      expect(failedBeforeRetry.status, 'failed');
      expect(failedBeforeRetry.attempts, greaterThan(0));
      expect(failedBeforeRetry.nextRetryAt, isNotNull);

      await Future.wait(<Future<void>>[
        store.sync.retryFailed(target: 'host'),
        store.sync.retryFailed(target: 'host'),
      ]);

      final recovered =
          store.sync.queue.singleWhere((item) => item.id == hostQueue.id);
      expect(recovered.status, 'pending');
      expect(recovered.attempts, failedBeforeRetry.attempts);
      expect(recovered.nextRetryAt, isNull);
      await store.sync.retryFailed(target: 'host');
      expect(
        store.sync.queue.singleWhere((item) => item.id == hostQueue.id).status,
        'pending',
      );
      final reopened = await fixture.reopen();
      final persisted =
          reopened.sync.queue.singleWhere((item) => item.id == hostQueue.id);
      expect(persisted.status, 'pending');
      expect(persisted.attempts, failedBeforeRetry.attempts);
    });

    test('Direct Host peer acknowledgment settles only acknowledged queued changes and persists idempotently',
        () async {
      // AUD-T01C-W24-012: local peer-ACK precondition, scoped settlement, reopen.
      final fixture = await _readyW24Store(
        role: DeviceRole.host,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24ProductWithId('w24-ack-one'));
      await store.catalog.addOrUpdateProduct(_w24ProductWithId('w24-ack-two'));
      final changes = store.sync.pendingChanges
          .where((change) => change.entityId.startsWith('w24-ack-'))
          .toList();
      expect(changes.length, 2);
      final ackChangeIds = changes.map((change) => change.id).toSet();
      expect(
        store.sync.queue
            .where((item) => ackChangeIds.contains(item.changeId))
            .length,
        2,
      );
      final safeSequence = changes.map((change) => change.sequence).reduce(
            (left, right) => left > right ? left : right,
          );
      const unacknowledgedProduct = 'w24-unacknowledged';
      await store.catalog.addOrUpdateProduct(
        _w24ProductWithId(unacknowledgedProduct),
      );
      final unacknowledged = store.sync.pendingChanges.singleWhere(
        (change) => change.entityId == unacknowledgedProduct,
      );
      expect(unacknowledged.sequence, greaterThan(safeSequence));
      expect(
        store.sync.queue.singleWhere(
          (item) => item.changeId == unacknowledged.id && item.target == 'host',
        ).status,
        'pending',
      );
      await SyncDeviceStateStore.recordPeerSyncResult(
        deviceId: 'W24-ACK-PEER',
        transport: 'direct',
        ackSequence: safeSequence,
      );

      final settled = await store.sync.settleHostQueueThroughPeerAck();
      expect(settled, 2);
      expect(
        store.sync.queue
            .where((item) => ackChangeIds.contains(item.changeId))
            .every((item) => item.status == 'synced'),
        isTrue,
      );
      expect(
        store.sync.changes
            .where((change) => change.entityId.startsWith('w24-ack-'))
            .every((change) => change.isSynced),
        isTrue,
      );
      expect(
        store.sync.queue.singleWhere(
          (item) => item.changeId == unacknowledged.id && item.target == 'host',
        ).status,
        'pending',
      );
      expect(store.sync.pendingChanges.map((change) => change.id),
          contains(unacknowledged.id));
      expect(await store.sync.settleHostQueueThroughPeerAck(), 0);

      final reopened = await fixture.reopen();
      expect(
        reopened.sync.queue
            .where((item) => ackChangeIds.contains(item.changeId))
            .every((item) => item.status == 'synced'),
        isTrue,
      );
      expect(
        reopened.sync.changes
            .where((change) => change.entityId.startsWith('w24-ack-'))
            .every((change) => change.isSynced),
        isTrue,
      );
      expect(
        reopened.sync.queue.singleWhere(
          (item) => item.changeId == unacknowledged.id && item.target == 'host',
        ).status,
        'pending',
      );
      expect(reopened.sync.pendingChanges.map((change) => change.id),
          contains(unacknowledged.id));
    });

    test('successful sync compaction keeps recent changes at the active peer acknowledgment floor',
        () async {
      // AUD-T01C-W24-013: bounded local compaction and reopened history.
      final fixture = await _readyW24Store(
        role: DeviceRole.host,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);
      final store = fixture.store;
      for (var index = 1; index <= 4; index += 1) {
        await store.catalog.addOrUpdateProduct(
          _w24ProductWithId('w24-compact-$index'),
        );
      }
      final changes = store.sync.pendingChanges
          .where((change) => change.entityId.startsWith('w24-compact-'))
          .toList();
      expect(changes.length, 4);
      final beforePeerAck = store.sync.changes.length;
      final skipped = await store.sync.compactSyncedHistoryForMaintenance(
        keepRecentSyncedChanges: 1,
        minChangesBeforeCompact: 2,
      );
      expect(skipped['skipped'], 1);
      expect(store.sync.changes.length, beforePeerAck);
      await store.sync.markAcknowledged(changes.map((change) => change.id));
      final floor = changes.singleWhere(
        (change) => change.entityId == 'w24-compact-2',
      ).sequence;
      for (final change in changes) {
        if (change.entityId == 'w24-compact-1') {
          expect(change.sequence, lessThan(floor));
        } else if (change.entityId != 'w24-compact-2') {
          expect(change.sequence, greaterThan(floor));
        }
      }
      Set<String> fixtureEntityIds(AppStore app) => app.sync.changes
          .where((change) => change.entityId.startsWith('w24-compact-'))
          .map((change) => change.entityId)
          .toSet();
      const retained = <String>{
        'w24-compact-2',
        'w24-compact-3',
        'w24-compact-4',
      };
      await SyncDeviceStateStore.recordPeerSyncResult(
        deviceId: 'W24-COMPACT-PEER',
        transport: 'direct',
        ackSequence: floor,
      );

      final compacted = await store.sync.compactSyncedHistoryForMaintenance(
        keepRecentSyncedChanges: 1,
        minChangesBeforeCompact: 2,
      );
      expect(compacted['safeFloorSequence'], floor);
      expect(compacted['removedChanges'], greaterThan(0));
      expect(compacted['removedQueue'], greaterThan(0));
      expect(compacted['remainingChanges'], greaterThanOrEqualTo(3));
      expect(fixtureEntityIds(store), retained);
      final remainingBeforeReplay = store.sync.changes.length;
      final replay = await store.sync.compactSyncedHistoryForMaintenance(
        keepRecentSyncedChanges: 1,
        minChangesBeforeCompact: 2,
      );
      expect(replay['removedChanges'], 0);
      expect(store.sync.changes.length, remainingBeforeReplay);

      final reopened = await fixture.reopen();
      expect(reopened.sync.changes.length, remainingBeforeReplay);
      expect(fixtureEntityIds(reopened), retained);
    });

    test('persisted Host sync work recovers stale state once and leaves unrelated targets unchanged',
        () async {
      // AUD-T01C-W24-009: queue recovery in SQLite with replay and reopen.
      final fixture = await _readyW24Store(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(_w24Product());
      final change = store.sync.pendingChanges
          .singleWhere((item) => item.entityId == 'w24-product');
      await store.sync.markPushInProgress(<String>[change.id]);
      expect(
        store.sync.queue.singleWhere((item) => item.changeId == change.id).status,
        'inProgress',
      );

      await store.sync.recoverStale(
        target: 'host',
        staleAfter: Duration.zero,
      );

      final recovered =
          store.sync.queue.singleWhere((item) => item.changeId == change.id);
      expect(recovered.status, 'pending');
      expect(recovered.lastError,
          'Recovered stale in-progress sync item after timeout/crash.');
      final updatedAt = recovered.updatedAt;
      await store.sync.recoverStale(
        target: 'host',
        staleAfter: Duration.zero,
      );
      expect(
        store.sync.queue.singleWhere((item) => item.changeId == change.id).updatedAt,
        updatedAt,
      );

      final reopened = await fixture.reopen();
      final persisted = reopened.sync.queue
          .singleWhere((item) => item.changeId == change.id);
      expect(persisted.status, 'pending');
      expect(persisted.lastError, recovered.lastError);
    });
  });
}
