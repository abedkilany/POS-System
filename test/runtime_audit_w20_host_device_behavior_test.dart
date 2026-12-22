import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

const _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
final _secureStorageValues = <String, String>{};

class _W20Fixture {
  _W20Fixture(this.directory, AppStore store) : _currentStore = store {
    _stores.add(store);
  }

  final Directory directory;
  final List<AppStore> _stores = <AppStore>[];
  AppStore _currentStore;
  AppStore get store => _currentStore;
  String get databasePath =>
      '${directory.path}${Platform.pathSeparator}w20.sqlite';

  Future<AppStore> reopen() async {
    final previous = _currentStore;
    await _releaseStore(previous);
    await SqliteMigrationManager.shutdown();
    await LocalDatabaseService.resetForTesting();
    final database = VentioDriftDatabase(
      NativeDatabase.createInBackground(File(databasePath)),
    );
    await database.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(database);
    await LocalDatabaseService.initialize();
    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    _currentStore = reloaded;
    _stores.add(reloaded);
    return reloaded;
  }

  Future<void> close() async {
    try {
      for (final store in List<AppStore>.from(_stores)) {
        await _releaseStore(store);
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

  Future<void> _releaseStore(AppStore store) async {
    if (!_stores.remove(store)) return;
    try {
      await store.runtime.prepareForShutdown();
    } finally {
      store.dispose();
    }
  }
}

Future<_W20Fixture> _readyW20Store({required DeviceRole role}) async {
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
  final directory = await Directory.systemTemp.createTemp('ventio_w20_');
  final database = VentioDriftDatabase(
    NativeDatabase.createInBackground(
      File('${directory.path}${Platform.pathSeparator}w20.sqlite'),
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
    storeId: 'ST-W20TEST',
    branchId: 'BR-W20TEST',
    storeName: 'W20 Isolated Store',
    username: 'admin',
    password: 'AdminPass123',
    hostDeviceId: role == DeviceRole.client ? 'W20-HOST' : null,
    deviceRole: role,
  );
  return _W20Fixture(directory, store);
}

void main() {
  group('T01c W20 host transfer and device lifecycle behavior', () {
    test('client host-transfer request persists a scoped pending request and sync change',
        () async {
      // AUD-T01C-W20-001 covers request creation, local persistence/reload,
      // and enqueueing the sync-side change. No control-plane result is inferred.
      final fixture = await _readyW20Store(role: DeviceRole.client);
      addTearDown(fixture.close);
      final store = fixture.store;

      await store.sync.requestHostTransfer(reason: '  owner rotation  ');

      final raw = LocalDatabaseService.getString('host_transfer_request_v1');
      expect(raw, isNotNull);
      final request = jsonDecode(raw!) as Map<String, dynamic>;
      expect(request['requestingDeviceId'], store.sync.deviceId);
      expect(request['storeId'], 'ST-W20TEST');
      expect(request['branchId'], 'BR-W20TEST');
      expect(request['hostDeviceId'], 'W20-HOST');
      expect(request['reason'], 'owner rotation');
      expect(request['status'], 'pending');
      expect(DateTime.tryParse(request['requestedAt'] as String), isNotNull);
      expect(store.sync.pendingCount, greaterThan(0));
      expect(
        store.sync.pendingChanges.any(
          (change) => change.entityType == 'host_transfer' &&
              change.entityId == store.sync.deviceId &&
              change.operation == 'request',
        ),
        isTrue,
      );

      final reloaded = await fixture.reopen();
      final persisted = jsonDecode(
        LocalDatabaseService.getString('host_transfer_request_v1')!,
      ) as Map<String, dynamic>;
      expect(persisted['requestingDeviceId'], store.sync.deviceId);
      expect(persisted['status'], 'pending');
      expect(reloaded.runtime.identity.deviceRole, DeviceRole.client);
    });

    test('failed Direct request retry preserves the locally owned pending transfer request',
        () async {
      // AUD-T01C-W20-016: external request failure does not rewrite local ownership.
      final fixture = await _readyW20Store(role: DeviceRole.client);
      addTearDown(fixture.close);
      final clientStore = fixture.store;
      await clientStore.sync.requestHostTransfer(reason: 'owner rotation');
      final beforeRaw =
          LocalDatabaseService.getString('host_transfer_request_v1')!;
      final beforeRequest = jsonDecode(beforeRaw) as Map<String, dynamic>;
      expect(beforeRequest['status'], 'pending');
      expect(beforeRequest['requestingDeviceId'], clientStore.sync.deviceId);
      expect(beforeRequest['hostDeviceId'], 'W20-HOST');
      final beforeChangeIds = clientStore.sync.changes
          .where((change) =>
              change.entityType == 'host_transfer' &&
              change.operation == 'request')
          .map((change) => change.id)
          .toSet();
      var calls = 0;
      final requestBodies = <Map<String, dynamic>>[];
      final httpClient = MockClient((request) async {
        calls += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/sync/host-transfer/request');
        requestBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return calls == 1
            ? http.Response('fixture offline', 503)
            : http.Response('{"ok":true}', 200);
      });
      addTearDown(httpClient.close);
      const settings = VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'http://control-plane.test',
      );
      final service =
          DirectControlPlaneService(clientStore, client: httpClient);

      final failed = await service.requestHostTransfer(
        settings,
        reason: 'owner rotation',
      );
      expect(failed.ok, isFalse);
      expect(failed.message, contains('503'));
      expect(
        LocalDatabaseService.getString('host_transfer_request_v1'),
        beforeRaw,
      );
      expect(
        clientStore.sync.changes
            .where((change) =>
                change.entityType == 'host_transfer' &&
                change.operation == 'request')
            .map((change) => change.id)
            .toSet(),
        beforeChangeIds,
      );

      final retried = await service.requestHostTransfer(
        settings,
        reason: 'owner rotation',
      );
      expect(retried.ok, isTrue);
      expect(calls, 2);
      for (final body in requestBodies) {
        expect(body['storeId'], 'ST-W20TEST');
        expect(body['branchId'], 'BR-W20TEST');
        expect(body['requestingDeviceId'], clientStore.sync.deviceId);
        expect(body['currentHostDeviceId'], 'W20-HOST');
        expect(body['reason'], 'owner rotation');
      }
      expect(
        LocalDatabaseService.getString('host_transfer_request_v1'),
        beforeRaw,
      );
      expect(
        clientStore.sync.changes
            .where((change) =>
                change.entityType == 'host_transfer' &&
                change.operation == 'request')
            .map((change) => change.id)
            .toSet(),
        beforeChangeIds,
      );
      final reopened = await fixture.reopen();
      final persisted = jsonDecode(
        LocalDatabaseService.getString('host_transfer_request_v1')!,
      ) as Map<String, dynamic>;
      expect(persisted, beforeRequest);
      expect(reopened.runtime.identity.deviceRole, DeviceRole.client);
      expect(
        reopened.sync.changes
            .where((change) =>
                change.entityType == 'host_transfer' &&
                change.operation == 'request')
            .map((change) => change.id)
            .toSet(),
        beforeChangeIds,
      );
    });

    test('client without sync permission cannot create or persist a host-transfer request',
        () async {
      // AUD-T01C-W20-017: user permission denial is mutation-free after reopen.
      final fixture = await _readyW20Store(role: DeviceRole.client);
      addTearDown(fixture.close);
      final clientStore = fixture.store;
      expect(
        await clientStore.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'AdminPass123',
        ),
        isTrue,
      );
      final limitedPermissions = Set<String>.from(AppPermission.all)
        ..remove(AppPermission.syncManage);
      await clientStore.security.addOrUpdateRole(
        UserRole(
          id: 'w20-no-sync-manage',
          name: 'W20 no sync permission',
          permissions: limitedPermissions,
        ),
      );
      expect(
        await clientStore.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'AdminPass123',
        ),
        isTrue,
      );
      await clientStore.security.addOrUpdateUser(
        const AppUser(
          id: 'w20-limited-user',
          fullName: 'W20 Limited User',
          username: 'w20-limited',
          passwordHash: '',
          roleId: 'w20-no-sync-manage',
        ),
        password: 'LimitedPass123',
      );
      expect(
        await clientStore.security.login('w20-limited', 'LimitedPass123'),
        isTrue,
      );
      expect(clientStore.security.hasPermission(AppPermission.syncManage),
          isFalse);
      final changesBeforeRequest = clientStore.sync.changes.length;

      await expectLater(
        clientStore.sync.requestHostTransfer(reason: 'not authorized'),
        throwsA(isA<StateError>()),
      );
      expect(
        LocalDatabaseService.getString('host_transfer_request_v1'),
        isNull,
      );
      expect(clientStore.sync.changes.length, changesBeforeRequest);
      expect(
        clientStore.sync.changes.where(
          (change) => change.entityType == 'host_transfer',
        ),
        isEmpty,
      );

      final reopened = await fixture.reopen();
      expect(reopened.security.hasPermission(AppPermission.syncManage), isFalse);
      expect(reopened.runtime.identity.deviceRole, DeviceRole.client);
      expect(
        LocalDatabaseService.getString('host_transfer_request_v1'),
        isNull,
      );
      expect(reopened.sync.changes.length, changesBeforeRequest);
      expect(
        reopened.sync.changes.where(
          (change) => change.entityType == 'host_transfer',
        ),
        isEmpty,
      );
    });

    test('concurrent client transfer requests keep one owner and retain both reason events',
        () async {
      // AUD-T01C-W20-020: concurrent request ownership and event history.
      final fixture = await _readyW20Store(role: DeviceRole.client);
      addTearDown(fixture.close);
      final clientStore = fixture.store;
      const reasons = <String>{'owner rotation A', 'owner rotation B'};

      await Future.wait<void>(<Future<void>>[
        clientStore.sync.requestHostTransfer(reason: 'owner rotation A'),
        clientStore.sync.requestHostTransfer(reason: 'owner rotation B'),
      ]);

      final raw =
          LocalDatabaseService.getString('host_transfer_request_v1')!;
      final request = jsonDecode(raw) as Map<String, dynamic>;
      expect(request['requestingDeviceId'], clientStore.sync.deviceId);
      expect(request['storeId'], 'ST-W20TEST');
      expect(request['branchId'], 'BR-W20TEST');
      expect(request['hostDeviceId'], 'W20-HOST');
      expect(request['status'], 'pending');
      expect(reasons, contains(request['reason']));
      expect(clientStore.runtime.identity.deviceRole, DeviceRole.client);
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        isNull,
      );
      final requestChanges = clientStore.sync.changes
          .where((change) =>
              change.entityType == 'host_transfer' &&
              change.operation == 'request')
          .toList();
      expect(requestChanges.length, 2);
      expect(
        requestChanges.map((change) => change.payload['reason']).toSet(),
        reasons,
      );
      expect(
        requestChanges.every(
          (change) => change.entityId == clientStore.sync.deviceId,
        ),
        isTrue,
      );

      final reopened = await fixture.reopen();
      final persisted = jsonDecode(
        LocalDatabaseService.getString('host_transfer_request_v1')!,
      ) as Map<String, dynamic>;
      expect(persisted['requestingDeviceId'], clientStore.sync.deviceId);
      expect(persisted['storeId'], 'ST-W20TEST');
      expect(persisted['branchId'], 'BR-W20TEST');
      expect(persisted['hostDeviceId'], 'W20-HOST');
      expect(persisted['status'], 'pending');
      expect(reasons, contains(persisted['reason']));
      expect(reopened.runtime.identity.deviceRole, DeviceRole.client);
      final persistedReasons = reopened.sync.changes
          .where((change) =>
              change.entityType == 'host_transfer' &&
              change.operation == 'request')
          .map((change) => change.payload['reason'])
          .toSet();
      expect(persistedReasons, reasons);
    });

    test('host transfer rejects host requests and empty or self approval targets',
        () async {
      // AUD-T01C-W20-002 covers the invalid role and target boundaries.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);
      final host = fixture.store;

      await expectLater(
        host.sync.requestHostTransfer(),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        host.sync.approveHostTransfer('   '),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        host.sync.approveHostTransfer(host.sync.deviceId),
        throwsA(isA<ArgumentError>()),
      );
      expect(LocalDatabaseService.getString('host_transfer_approved_device_v1'),
          isNull);
    });

    test('host approval records a different client and leaves activation pending',
        () async {
      // AUD-T01C-W20-003 covers the local approval state transition only.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);
      final host = fixture.store;

      await host.sync.approveHostTransfer('W20-CLIENT');

      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        'W20-CLIENT',
      );
      final request = jsonDecode(
        LocalDatabaseService.getString('host_transfer_request_v1')!,
      ) as Map<String, dynamic>;
      expect(request['requestingDeviceId'], 'W20-CLIENT');
      expect(request['approvedByHostDeviceId'], host.sync.deviceId);
      expect(request['status'], 'approved_pending_activation');
      expect(host.runtime.identity.deviceRole, DeviceRole.host);
      expect(host.sync.pendingCount, greaterThan(0));
      expect(
        host.sync.pendingChanges.any(
          (change) => change.entityType == 'host_transfer' &&
              change.entityId == 'W20-CLIENT' &&
              change.operation == 'approve',
        ),
        isTrue,
      );
    });

    test('Direct approval failure and retry do not mutate local transfer state',
        () async {
      // AUD-T01C-W20-007: fake control-plane failure boundary and local commit.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);
      final host = fixture.store;
      const requestingDeviceId = 'W20-RETRY-CLIENT';
      var callCount = 0;
      final requestBodies = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        callCount += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/sync/host-transfer/approve');
        requestBodies.add(
          jsonDecode(request.body) as Map<String, dynamic>,
        );
        return callCount == 1
            ? http.Response('fixture unavailable', 503)
            : http.Response('{"ok":true}', 200);
      });
      addTearDown(client.close);
      final service = DirectControlPlaneService(host, client: client);
      const settings = VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'http://control-plane.test',
      );

      final failed =
          await service.approveHostTransfer(settings, requestingDeviceId);
      expect(failed.ok, isFalse);
      expect(failed.message, contains('503'));
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        isNull,
      );
      expect(
        host.sync.pendingChanges.where(
          (change) => change.entityType == 'host_transfer',
        ),
        isEmpty,
      );

      final retried =
          await service.approveHostTransfer(settings, requestingDeviceId);
      expect(retried.ok, isTrue);
      expect(callCount, 2);
      for (final body in requestBodies) {
        expect(body['storeId'], 'ST-W20TEST');
        expect(body['branchId'], 'BR-W20TEST');
        expect(body['requestingDeviceId'], requestingDeviceId);
        expect(body['approvedByHostDeviceId'], host.sync.deviceId);
      }
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        isNull,
      );
      expect(
        host.sync.pendingChanges.where(
          (change) => change.entityType == 'host_transfer',
        ),
        isEmpty,
      );

      await host.sync.approveHostTransfer(requestingDeviceId);
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        requestingDeviceId,
      );
      expect(
        host.sync.pendingChanges.where(
          (change) => change.entityType == 'host_transfer' &&
              change.entityId == requestingDeviceId,
        ),
        isNotEmpty,
      );
    });

    test('non-Host approval is refused before request and preserves client ownership after reopen',
        () async {
      // AUD-T01C-W20-008: non-owner gate prevents transfer approval side effects.
      final fixture = await _readyW20Store(role: DeviceRole.client);
      addTearDown(fixture.close);
      final clientStore = fixture.store;
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount += 1;
        return http.Response('{"ok":true}', 200);
      });
      addTearDown(client.close);
      const settings = VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'http://control-plane.test',
      );
      final result = await DirectControlPlaneService(
        clientStore,
        client: client,
      ).approveHostTransfer(settings, 'W20-FOREIGN-TARGET');

      expect(result.ok, isFalse);
      expect(result.message, contains('Only Hosts'));
      expect(requestCount, 0);
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        isNull,
      );
      expect(
        clientStore.sync.pendingChanges.where(
          (change) => change.entityType == 'host_transfer',
        ),
        isEmpty,
      );
      final beforeReopen = clientStore.runtime.identity;
      final reopened = await fixture.reopen();
      expect(reopened.runtime.identity.deviceId, beforeReopen.deviceId);
      expect(reopened.runtime.identity.deviceRole, DeviceRole.client);
      expect(reopened.runtime.identity.hostDeviceId, 'W20-HOST');
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        isNull,
      );
      expect(requestCount, 0);
    });

    test('concurrent approvals for distinct clients keep the persisted target coherent',
        () async {
      // AUD-T01C-W20-011: concurrent target ownership and event attribution.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);
      final host = fixture.store;
      const targets = <String>{'W20-CONCURRENT-A', 'W20-CONCURRENT-B'};

      await Future.wait<void>(<Future<void>>[
        host.sync.approveHostTransfer('W20-CONCURRENT-A'),
        host.sync.approveHostTransfer('W20-CONCURRENT-B'),
      ]);

      final approvedTarget = LocalDatabaseService.getString(
        'host_transfer_approved_device_v1',
      );
      final request = jsonDecode(
        LocalDatabaseService.getString('host_transfer_request_v1')!,
      ) as Map<String, dynamic>;
      expect(targets, contains(approvedTarget));
      expect(request['requestingDeviceId'], approvedTarget);
      expect(request['status'], 'approved_pending_activation');
      expect(host.runtime.identity.deviceRole, DeviceRole.host);
      final approvals = host.sync.changes
          .where((change) =>
              change.entityType == 'host_transfer' &&
              change.operation == 'approve')
          .toList();
      expect(
        approvals.map((change) => change.entityId).toSet(),
        containsAll(targets),
      );
      for (final approval in approvals) {
        expect(approval.payload['approvedDeviceId'], approval.entityId);
        expect(
          approval.payload['approvedByHostDeviceId'],
          host.sync.deviceId,
        );
      }

      final reopened = await fixture.reopen();
      final persistedTarget = LocalDatabaseService.getString(
        'host_transfer_approved_device_v1',
      );
      final persistedRequest = jsonDecode(
        LocalDatabaseService.getString('host_transfer_request_v1')!,
      ) as Map<String, dynamic>;
      expect(persistedTarget, approvedTarget);
      expect(persistedRequest['requestingDeviceId'], persistedTarget);
      expect(reopened.runtime.identity.deviceRole, DeviceRole.host);
      expect(
        reopened.sync.changes
            .where((change) =>
                change.entityType == 'host_transfer' &&
                change.operation == 'approve')
            .map((change) => change.entityId)
            .toSet(),
        containsAll(targets),
      );
    });

    test('client without sync permission preserves approved transfer for an authorized owner',
        () async {
      // AUD-T01C-W20-018: authorization denial leaves one safe retry path.
      final fixture = await _readyW20Store(role: DeviceRole.client);
      addTearDown(fixture.close);
      final clientStore = fixture.store;
      final deviceId = clientStore.runtime.identity.deviceId;
      await LocalDatabaseService.setString(
        'host_transfer_approved_device_v1',
        deviceId,
      );
      expect(
        await clientStore.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'AdminPass123',
        ),
        isTrue,
      );
      final limitedPermissions = Set<String>.from(AppPermission.all)
        ..remove(AppPermission.syncManage);
      await clientStore.security.addOrUpdateRole(
        UserRole(
          id: 'w20-transfer-limited',
          name: 'W20 transfer limited',
          permissions: limitedPermissions,
        ),
      );
      expect(
        await clientStore.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'AdminPass123',
        ),
        isTrue,
      );
      await clientStore.security.addOrUpdateUser(
        const AppUser(
          id: 'w20-transfer-limited-user',
          fullName: 'W20 Transfer Limited',
          username: 'w20-transfer-limited',
          passwordHash: '',
          roleId: 'w20-transfer-limited',
        ),
        password: 'LimitedPass123',
      );
      expect(
        await clientStore.security.login(
          'w20-transfer-limited',
          'LimitedPass123',
        ),
        isTrue,
      );

      await expectLater(
        clientStore.sync.activateApprovedHostTransfer(),
        throwsA(isA<StateError>()),
      );
      expect(clientStore.runtime.identity.deviceRole, DeviceRole.client);
      expect(clientStore.runtime.identity.hostDeviceId, 'W20-HOST');
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        deviceId,
      );
      expect(
        clientStore.sync.changes.where(
          (change) => change.entityType == 'host_transfer',
        ),
        isEmpty,
      );

      expect(await clientStore.security.login('admin', 'AdminPass123'), isTrue);
      await clientStore.sync.activateApprovedHostTransfer();
      expect(clientStore.runtime.identity.deviceRole, DeviceRole.host);
      expect(clientStore.runtime.identity.deviceId, deviceId);
      expect(clientStore.runtime.identity.hostDeviceId, isEmpty);
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        isEmpty,
      );
      expect(
        clientStore.sync.changes.where(
          (change) => change.entityType == 'host_transfer' &&
              change.operation == 'HOST_CHANGED',
        ).length,
        1,
      );

      final reopened = await fixture.reopen();
      expect(reopened.runtime.identity.deviceRole, DeviceRole.host);
      expect(reopened.runtime.identity.deviceId, deviceId);
      expect(reopened.runtime.identity.hostDeviceId, isEmpty);
      expect(
        reopened.sync.changes.where(
          (change) => change.entityType == 'host_transfer' &&
              change.operation == 'HOST_CHANGED',
        ).length,
        1,
      );
    });

    test('client activates only an approved local transfer and persists Host role',
        () async {
      // AUD-T01C-W20-004 seeds the already-approved precondition locally; it
      // does not claim that a remote host approved or accepted the transfer.
      final fixture = await _readyW20Store(role: DeviceRole.client);
      addTearDown(fixture.close);
      final client = fixture.store;

      await expectLater(
        client.sync.activateApprovedHostTransfer(),
        throwsA(isA<StateError>()),
      );
      await LocalDatabaseService.setString(
        'host_transfer_approved_device_v1',
        client.sync.deviceId,
      );

      await client.sync.activateApprovedHostTransfer();

      expect(client.runtime.identity.deviceRole, DeviceRole.host);
      expect(client.runtime.identity.hostDeviceId, isEmpty);
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        isEmpty,
      );
      final persistedIdentity = jsonDecode(
        LocalDatabaseService.getString('app_identity_v1')!,
      ) as Map<String, dynamic>;
      expect(persistedIdentity['deviceRole'], 'host');
      expect(persistedIdentity['hostDeviceId'], isEmpty);
      expect(client.sync.pendingCount, greaterThan(0));
      expect(
        client.sync.pendingChanges.any(
          (change) => change.entityType == 'host_transfer' &&
              change.operation == 'HOST_CHANGED' &&
              change.payload['newHostDeviceId'] == client.sync.deviceId,
        ),
        isTrue,
      );

      final reloaded = await fixture.reopen();
      expect(reloaded.runtime.identity.deviceRole, DeviceRole.host);
      expect(reloaded.runtime.identity.hostDeviceId, isEmpty);
    });

    test('foreign approval cannot transfer this client identity or consume its approval marker',
        () async {
      // AUD-T01C-W20-005: activation ownership guard leaves local state intact.
      final fixture = await _readyW20Store(role: DeviceRole.client);
      addTearDown(fixture.close);
      final client = fixture.store;
      final before = client.runtime.identity;
      await LocalDatabaseService.setString(
        'host_transfer_approved_device_v1',
        'W20-OTHER-CLIENT',
      );

      await expectLater(
        client.sync.activateApprovedHostTransfer(),
        throwsA(isA<StateError>()),
      );

      expect(client.runtime.identity.deviceId, before.deviceId);
      expect(client.runtime.identity.deviceRole, DeviceRole.client);
      expect(client.runtime.identity.hostDeviceId, 'W20-HOST');
      expect(client.sync.pendingChanges.where(
        (change) => change.entityType == 'host_transfer' &&
            change.operation == 'HOST_CHANGED',
      ), isEmpty);
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        'W20-OTHER-CLIENT',
      );
      final reopened = await fixture.reopen();
      expect(reopened.runtime.identity.deviceId, before.deviceId);
      expect(reopened.runtime.identity.deviceRole, DeviceRole.client);
      expect(reopened.runtime.identity.hostDeviceId, 'W20-HOST');
    });

    test('device lifecycle flags and wipe tokens remain isolated across owners and reopen',
        () async {
      // AUD-T01C-W20-006: per-device state transitions, retries, and durability.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);

      await SyncDeviceAccessStore.suspend(' device-A ');
      await SyncDeviceAccessStore.suspend('device-B');
      await SyncDeviceAccessStore.markWipePending(
        'device-A',
        deviceToken: 'token-A',
      );
      await SyncDeviceAccessStore.markWipePending(
        'device-B',
        deviceToken: 'token-B',
      );
      await SyncDeviceAccessStore.markWipePending(
        ' device-A ',
        deviceToken: ' token-A ',
      );

      expect(SyncDeviceAccessStore.isSuspended('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isSuspended('device-B'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches('device-A', 'token-A'),
        isTrue,
      );
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches('device-A', 'token-B'),
        isFalse,
      );

      await SyncDeviceAccessStore.markDeleted(
        'device-A',
        deviceToken: 'token-A',
      );
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches('device-B', 'token-B'),
        isTrue,
      );

      final reopened = await fixture.reopen();
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(SyncDeviceAccessStore.deletedTokenMatches('device-A', 'token-A'),
          isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches('device-B', 'token-B'),
        isTrue,
      );
      expect(reopened.runtime.identity.deviceRole, DeviceRole.host);
    });

    test('concurrent Host-transfer activation and replay produce one local role change',
        () async {
      // AUD-T01C-W20-009: concurrent activation has one owner transition.
      final fixture = await _readyW20Store(role: DeviceRole.client);
      addTearDown(fixture.close);
      final client = fixture.store;
      final deviceId = client.runtime.identity.deviceId;
      await LocalDatabaseService.setString(
        'host_transfer_approved_device_v1',
        deviceId,
      );

      Future<bool> activateOnce() async {
        try {
          await client.sync.activateApprovedHostTransfer();
          return true;
        } catch (_) {
          return false;
        }
      }

      final simultaneous = await Future.wait<bool>(<Future<bool>>[
        activateOnce(),
        activateOnce(),
      ]);
      expect(simultaneous.where((activated) => activated).length, 1);
      expect(client.runtime.identity.deviceRole, DeviceRole.host);
      expect(client.runtime.identity.deviceId, deviceId);
      expect(client.runtime.identity.hostDeviceId, isEmpty);
      final changesAfterActivation = client.sync.changes.length;
      expect(
        client.sync.changes.where(
          (change) => change.entityType == 'host_transfer' &&
              change.operation == 'HOST_CHANGED',
        ).length,
        1,
      );
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        isEmpty,
      );

      await expectLater(
        client.sync.activateApprovedHostTransfer(),
        throwsA(isA<StateError>()),
      );
      expect(client.sync.changes.length, changesAfterActivation);
      expect(
        client.sync.changes.where(
          (change) => change.entityType == 'host_transfer' &&
              change.operation == 'HOST_CHANGED',
        ).length,
        1,
      );
      final reopened = await fixture.reopen();
      expect(reopened.runtime.identity.deviceRole, DeviceRole.host);
      expect(reopened.runtime.identity.deviceId, deviceId);
      expect(reopened.runtime.identity.hostDeviceId, isEmpty);
      expect(reopened.sync.changes.length, changesAfterActivation);
      expect(
        reopened.sync.changes.where(
          (change) => change.entityType == 'host_transfer' &&
              change.operation == 'HOST_CHANGED',
        ).length,
        1,
      );
    });

    test('wipe-token rotation invalidates stale ownership tokens without affecting another device',
        () async {
      // AUD-T01C-W20-010: rotate one device token and preserve the peer boundary.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);

      await SyncDeviceAccessStore.markWipePending(
        'device-A',
        deviceToken: 'token-A-old',
      );
      await SyncDeviceAccessStore.markWipePending(
        'device-B',
        deviceToken: 'token-B-current',
      );
      await SyncDeviceAccessStore.markWipePending(
        'device-A',
        deviceToken: 'token-A-current',
      );

      expect(SyncDeviceAccessStore.isWipePending('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches(
          'device-A',
          'token-A-old',
        ),
        isFalse,
      );
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches(
          'device-A',
          'token-A-current',
        ),
        isTrue,
      );
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches(
          'device-A',
          'token-B-current',
        ),
        isFalse,
      );
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches(
          'device-B',
          'token-B-current',
        ),
        isTrue,
      );

      await SyncDeviceAccessStore.markDeleted(
        'device-A',
        deviceToken: 'token-A-current',
      );
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isFalse);
      expect(
        SyncDeviceAccessStore.deletedTokenMatches('device-A', 'token-A-old'),
        isFalse,
      );
      expect(
        SyncDeviceAccessStore.deletedTokenMatches(
          'device-A',
          'token-A-current',
        ),
        isTrue,
      );
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches(
          'device-B',
          'token-B-current',
        ),
        isTrue,
      );

      await fixture.reopen();
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(
        SyncDeviceAccessStore.deletedTokenMatches(
          'device-A',
          'token-A-current',
        ),
        isTrue,
      );
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches(
          'device-B',
          'token-B-current',
        ),
        isTrue,
      );
    });

    test('LAN Host rejects suspended and removed devices while preserving exact wipe-token ownership',
        () async {
      // AUD-T01C-W20-012: local Host enforcement of per-device lifecycle state.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);
      final host = fixture.store;
      const deviceTokens = <String, String>{
        'device-deleted': 'token-deleted-current',
        'device-suspended': 'token-suspended-current',
        'device-wipe': 'token-wipe-current',
        'device-active': 'token-active-current',
      };
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: false,
        hostModeEnabled: true,
        setupComplete: true,
        mode: LanSyncDeviceMode.host,
        secret: 'W20-local-test-secret',
        pairedDevices: deviceTokens,
      ).save();
      await SyncDeviceAccessStore.markDeleted(
        'device-deleted',
        deviceToken: deviceTokens['device-deleted']!,
      );
      await SyncDeviceAccessStore.suspend('device-suspended');
      await SyncDeviceAccessStore.markWipePending(
        'device-wipe',
        deviceToken: deviceTokens['device-wipe']!,
      );

      final reservation =
          await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = reservation.port;
      await reservation.close();
      var service = LanSyncService(host);
      await service.startHost(port: port);
      final client = HttpClient();
      addTearDown(() async {
        client.close(force: true);
        await service.stopHost();
      });

      Future<(int, Map<String, dynamic>)> pullAs(
        String deviceId,
        String token,
      ) async {
        final request = await client.getUrl(
          Uri.parse('http://127.0.0.1:$port/changes/pull'),
        );
        request.headers.set('x-device-id', deviceId);
        request.headers.set('x-device-token', token);
        final response = await request.close();
        final body = await utf8.decoder.bind(response).join();
        return (
          response.statusCode,
          jsonDecode(body) as Map<String, dynamic>,
        );
      }

      Future<void> expectBlockedStates() async {
        final deleted = await pullAs(
          'device-deleted',
          deviceTokens['device-deleted']!,
        );
        expect(deleted.$1, HttpStatus.gone);
        expect(deleted.$2['action'], 'wipe_local_data');
        expect(deleted.$2['wipeRequired'], isTrue);

        final deletedWithStaleToken = await pullAs(
          'device-deleted',
          'token-deleted-stale',
        );
        expect(deletedWithStaleToken.$1, HttpStatus.unauthorized);
        expect(deletedWithStaleToken.$2['wipeRequired'], isNot(true));

        final suspended = await pullAs(
          'device-suspended',
          deviceTokens['device-suspended']!,
        );
        expect(suspended.$1, HttpStatus.forbidden);
        expect(suspended.$2['action'], 'suspended');

        final wipePending = await pullAs(
          'device-wipe',
          deviceTokens['device-wipe']!,
        );
        expect(wipePending.$1, HttpStatus.gone);
        expect(wipePending.$2['action'], 'wipe_local_data');

        final active = await pullAs(
          'device-active',
          deviceTokens['device-active']!,
        );
        expect(active.$1, HttpStatus.ok);
      }

      final changeCount = host.sync.changes.length;
      await expectBlockedStates();
      expect(host.sync.changes.length, changeCount);

      await service.stopHost();
      final reopened = await fixture.reopen();
      service = LanSyncService(reopened);
      await service.startHost(port: port);
      await expectBlockedStates();
      expect(reopened.sync.changes.length, changeCount);
    });

    test('LAN wipe acknowledgments require the addressed device token and retain pending records',
        () async {
      // AUD-T01C-W20-013: ACK validation is target-scoped and non-destructive.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);
      final host = fixture.store;
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: false,
        hostModeEnabled: true,
        setupComplete: true,
        mode: LanSyncDeviceMode.host,
        secret: 'W20-ack-local-secret',
        pairedDevices: const <String, String>{
          'device-A': 'token-A-current',
          'device-B': 'token-B-current',
        },
      ).save();
      await SyncDeviceAccessStore.markWipePending(
        'device-A',
        deviceToken: 'token-A-current',
      );
      await SyncDeviceAccessStore.markWipePending(
        'device-B',
        deviceToken: 'token-B-current',
      );

      final reservation =
          await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = reservation.port;
      await reservation.close();
      var service = LanSyncService(host);
      await service.startHost(port: port);
      final client = HttpClient();
      addTearDown(() async {
        client.close(force: true);
        await service.stopHost();
      });

      Future<(int, Map<String, dynamic>)> acknowledge(
        String deviceId,
        String token,
      ) async {
        final request = await client.postUrl(
          Uri.parse('http://127.0.0.1:$port/device-wipe-ack'),
        );
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(<String, String>{
          'deviceId': deviceId,
          'deviceToken': token,
        }));
        final response = await request.close();
        final body = await utf8.decoder.bind(response).join();
        return (
          response.statusCode,
          jsonDecode(body) as Map<String, dynamic>,
        );
      }

      final rejectedWrongToken =
          await acknowledge('device-A', 'token-A-stale');
      expect(rejectedWrongToken.$1, HttpStatus.unauthorized);
      final rejectedForeignToken =
          await acknowledge('device-A', 'token-B-current');
      expect(rejectedForeignToken.$1, HttpStatus.unauthorized);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isFalse);

      final accepted = await acknowledge('device-A', 'token-A-current');
      expect(accepted.$1, HttpStatus.ok);
      expect(accepted.$2['wipeConfirmed'], isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isFalse);
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches(
          'device-A',
          'token-A-current',
        ),
        isTrue,
      );
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches(
          'device-B',
          'token-B-current',
        ),
        isTrue,
      );
      final changesBeforeReopen = host.sync.changes.length;

      await service.stopHost();
      final reopened = await fixture.reopen();
      service = LanSyncService(reopened);
      await service.startHost(port: port);
      final replayedAck = await acknowledge('device-A', 'token-A-current');
      expect(replayedAck.$1, HttpStatus.ok);
      expect(replayedAck.$2['wipeConfirmed'], isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isFalse);
      expect(reopened.sync.changes.length, changesBeforeReopen);
    });

    test('concurrent duplicate wipe acknowledgments do not finalize either device deletion',
        () async {
      // AUD-T01C-W20-014: duplicate ACK race remains non-destructive.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);
      final host = fixture.store;
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: false,
        hostModeEnabled: true,
        setupComplete: true,
        mode: LanSyncDeviceMode.host,
        secret: 'W20-concurrent-ack-secret',
        pairedDevices: const <String, String>{
          'device-A': 'token-A-current',
          'device-B': 'token-B-current',
        },
      ).save();
      await SyncDeviceAccessStore.markWipePending(
        'device-A',
        deviceToken: 'token-A-current',
      );
      await SyncDeviceAccessStore.markWipePending(
        'device-B',
        deviceToken: 'token-B-current',
      );
      final reservation =
          await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = reservation.port;
      await reservation.close();
      var service = LanSyncService(host);
      await service.startHost(port: port);
      final client = HttpClient();
      addTearDown(() async {
        client.close(force: true);
        await service.stopHost();
      });

      Future<(int, Map<String, dynamic>)> acknowledge(
        String deviceId,
        String token,
      ) async {
        final request = await client.postUrl(
          Uri.parse('http://127.0.0.1:$port/device-wipe-ack'),
        );
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(<String, String>{
          'deviceId': deviceId,
          'deviceToken': token,
        }));
        final response = await request.close();
        final body = await utf8.decoder.bind(response).join();
        return (
          response.statusCode,
          jsonDecode(body) as Map<String, dynamic>,
        );
      }

      final changesBefore = host.sync.changes.length;
      final acknowledgments = await Future.wait<
          (int, Map<String, dynamic>)>(<Future<(int, Map<String, dynamic>)>>[
        acknowledge('device-A', 'token-A-current'),
        acknowledge('device-A', 'token-A-current'),
        acknowledge('device-B', 'token-B-current'),
      ]);
      expect(acknowledgments.map((result) => result.$1),
          everyElement(HttpStatus.ok));
      expect(acknowledgments.map((result) => result.$2['wipeConfirmed']),
          everyElement(isTrue));
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isFalse);
      expect(host.sync.changes.length, changesBefore);

      await service.stopHost();
      final reopened = await fixture.reopen();
      service = LanSyncService(reopened);
      await service.startHost(port: port);
      final repeatedAfterReopen = await Future.wait<
          (int, Map<String, dynamic>)>(<Future<(int, Map<String, dynamic>)>>[
        acknowledge('device-A', 'token-A-current'),
        acknowledge('device-B', 'token-B-current'),
      ]);
      expect(repeatedAfterReopen.map((result) => result.$1),
          everyElement(HttpStatus.ok));
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isFalse);
      expect(reopened.sync.changes.length, changesBefore);
    });

    test('resuming one device preserves its ACK cursor and leaves another device suspended',
        () async {
      // AUD-T01C-W20-015: resume is target-scoped and cursor-preserving.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);
      await SyncDeviceStateStore.recordPeerSyncResult(
        deviceId: 'device-A',
        transport: 'lan',
        ackSequence: 41,
      );
      await SyncDeviceStateStore.recordPeerSyncResult(
        deviceId: 'device-B',
        transport: 'lan',
        ackSequence: 73,
      );
      await SyncDeviceAccessStore.suspend('device-A');
      await SyncDeviceAccessStore.suspend('device-B');
      await SyncDeviceAccessStore.resume('device-A');
      await SyncDeviceAccessStore.resume(' device-A ');

      expect(SyncDeviceAccessStore.isSuspended('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isSuspended('device-B'), isTrue);
      final peerStates = <String, HostPeerSyncState>{
        for (final state in SyncDeviceStateStore.loadPeerStates())
          state.deviceId: state,
      };
      expect(peerStates['device-A']?.lastAckSequence, 41);
      expect(peerStates['device-B']?.lastAckSequence, 73);

      final reopened = await fixture.reopen();
      expect(SyncDeviceAccessStore.isSuspended('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isSuspended('device-B'), isTrue);
      final reopenedPeerStates = <String, HostPeerSyncState>{
        for (final state in SyncDeviceStateStore.loadPeerStates())
          state.deviceId: state,
      };
      expect(reopenedPeerStates['device-A']?.lastAckSequence, 41);
      expect(reopenedPeerStates['device-B']?.lastAckSequence, 73);
      expect(reopened.runtime.identity.deviceRole, DeviceRole.host);
    });

    test('concurrent permanent deletions retain each device and its own token',
        () async {
      // AUD-T01C-W20-019: concurrent target-scoped permanent-delete writes.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);
      await SyncDeviceAccessStore.markWipePending(
        'device-A',
        deviceToken: 'token-A-concurrent',
      );
      await SyncDeviceAccessStore.markWipePending(
        'device-B',
        deviceToken: 'token-B-concurrent',
      );

      await Future.wait<void>(<Future<void>>[
        SyncDeviceAccessStore.markDeleted(
          'device-A',
          deviceToken: 'token-A-concurrent',
        ),
        SyncDeviceAccessStore.markDeleted(
          'device-B',
          deviceToken: 'token-B-concurrent',
        ),
      ]);

      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isFalse);
      expect(
        SyncDeviceAccessStore.deletedTokenMatches(
          'device-A',
          'token-A-concurrent',
        ),
        isTrue,
      );
      expect(
        SyncDeviceAccessStore.deletedTokenMatches(
          'device-B',
          'token-B-concurrent',
        ),
        isTrue,
      );
      expect(
        SyncDeviceAccessStore.deletedTokenMatches(
          'device-A',
          'token-B-concurrent',
        ),
        isFalse,
      );
      expect(
        SyncDeviceAccessStore.deletedTokenMatches(
          'device-B',
          'token-A-concurrent',
        ),
        isFalse,
      );

      await fixture.reopen();
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isFalse);
      expect(
        SyncDeviceAccessStore.deletedTokenMatches(
          'device-A',
          'token-A-concurrent',
        ),
        isTrue,
      );
      expect(
        SyncDeviceAccessStore.deletedTokenMatches(
          'device-B',
          'token-B-concurrent',
        ),
        isTrue,
      );
    });

    test('replaying permanent deletion without a token preserves target and peer records',
        () async {
      // AUD-T01C-W20-021: deletion replay is idempotent and owner-scoped.
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);
      await SyncDeviceAccessStore.markWipePending(
        'device-A',
        deviceToken: 'token-A-delete',
      );
      await SyncDeviceAccessStore.markWipePending(
        'device-B',
        deviceToken: 'token-B-pending',
      );

      await SyncDeviceAccessStore.markDeleted(
        'device-A',
        deviceToken: 'token-A-delete',
      );
      await SyncDeviceAccessStore.markDeleted('device-A');
      await SyncDeviceAccessStore.markDeleted(' device-A ');

      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isFalse);
      expect(
        SyncDeviceAccessStore.deletedTokenMatches(
          'device-A',
          'token-A-delete',
        ),
        isTrue,
      );
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches(
          'device-B',
          'token-B-pending',
        ),
        isTrue,
      );

      await fixture.reopen();
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isFalse);
      expect(
        SyncDeviceAccessStore.deletedTokenMatches(
          'device-A',
          'token-A-delete',
        ),
        isTrue,
      );
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('device-B'), isTrue);
      expect(
        SyncDeviceAccessStore.wipePendingTokenMatches(
          'device-B',
          'token-B-pending',
        ),
        isTrue,
      );
    });

    test('Client cannot issue Direct suspend or revoke commands for Host-owned devices',
        () async {
      // AUD-T01C-W20-022: non-owner device command gates are mutation-free.
      final fixture = await _readyW20Store(role: DeviceRole.client);
      addTearDown(fixture.close);
      final clientStore = fixture.store;
      var requestCount = 0;
      final httpClient = MockClient((request) async {
        requestCount += 1;
        return http.Response('{"ok":true}', 200);
      });
      addTearDown(httpClient.close);
      const settings = VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'http://control-plane.test',
      );
      final service = DirectControlPlaneService(clientStore, client: httpClient);

      final suspend = await service.setDeviceSuspended(
        settings,
        'W20-OWNED-DEVICE',
        suspended: true,
      );
      final revoke = await service.revokeDevice(
        settings,
        'W20-OWNED-DEVICE',
      );

      expect(suspend.ok, isFalse);
      expect(suspend.message, contains('Only the Host'));
      expect(revoke.ok, isFalse);
      expect(revoke.message, contains('Only the Host'));
      expect(requestCount, 0);
      expect(SyncDeviceAccessStore.isSuspended('W20-OWNED-DEVICE'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('W20-OWNED-DEVICE'), isFalse);
      expect(SyncDeviceAccessStore.isDeleted('W20-OWNED-DEVICE'), isFalse);
      final changesBeforeReopen = clientStore.sync.changes.length;

      final reopened = await fixture.reopen();
      expect(reopened.runtime.identity.deviceRole, DeviceRole.client);
      expect(SyncDeviceAccessStore.isSuspended('W20-OWNED-DEVICE'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('W20-OWNED-DEVICE'), isFalse);
      expect(SyncDeviceAccessStore.isDeleted('W20-OWNED-DEVICE'), isFalse);
      expect(reopened.sync.changes.length, changesBeforeReopen);
      expect(requestCount, 0);
    });

    test('device suspension, wipe-pending, and deletion transitions persist independently by device',
        () async {
      final fixture = await _readyW20Store(role: DeviceRole.host);
      addTearDown(fixture.close);

      await SyncDeviceAccessStore.suspend(' device-A ');
      await SyncDeviceAccessStore.markWipePending(
        'device-A',
        deviceToken: 'token-A',
      );
      expect(SyncDeviceAccessStore.isSuspended('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isTrue);
      expect(SyncDeviceAccessStore.wipePendingTokenMatches('device-A', 'token-A'),
          isTrue);
      expect(SyncDeviceAccessStore.wipePendingTokenMatches('device-A', 'token-B'),
          isFalse);

      await SyncDeviceAccessStore.markDeleted(
        'device-A',
        deviceToken: 'token-A',
      );
      await SyncDeviceAccessStore.suspend('device-B');
      expect(SyncDeviceAccessStore.isWipePending('device-A'), isFalse);
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(SyncDeviceAccessStore.deletedTokenMatches('device-A', 'token-A'),
          isTrue);
      expect(SyncDeviceAccessStore.isSuspended('device-B'), isTrue);
      expect(SyncDeviceAccessStore.isDeleted('device-B'), isFalse);

      final reloaded = await fixture.reopen();
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isSuspended('device-B'), isTrue);
    });
  });
}
