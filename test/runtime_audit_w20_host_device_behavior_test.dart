import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

Future<AppStore> _readyW20Store({required DeviceRole role}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(const <String, Object>{});
  final secureStorageChannel =
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final secureStorage = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async {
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
      default:
        return null;
    }
  });
  LocalDatabaseService.clearInMemoryStoreForTesting();
  await SqliteMigrationManager.initializeFreshSqlite();
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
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
  return store;
}

void main() {
  group('T01c W20 host transfer and device lifecycle behavior', () {
    test('client host-transfer request persists a scoped pending request and sync change',
        () async {
      // AUD-T01C-W20-001 covers request creation, local persistence/reload,
      // and enqueueing the sync-side change. No control-plane result is inferred.
      final store = await _readyW20Store(role: DeviceRole.client);
      addTearDown(LocalDatabaseService.clearInMemoryStoreForTesting);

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

      final reloaded = AppStore();
      await reloaded.runtime.initialize();
      final persisted = jsonDecode(
        LocalDatabaseService.getString('host_transfer_request_v1')!,
      ) as Map<String, dynamic>;
      expect(persisted['requestingDeviceId'], store.sync.deviceId);
      expect(persisted['status'], 'pending');
      expect(reloaded.runtime.identity.deviceRole, DeviceRole.client);
    });

    test('host transfer rejects host requests and empty or self approval targets',
        () async {
      // AUD-T01C-W20-002 covers the invalid role and target boundaries.
      final host = await _readyW20Store(role: DeviceRole.host);
      addTearDown(LocalDatabaseService.clearInMemoryStoreForTesting);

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
      final host = await _readyW20Store(role: DeviceRole.host);
      addTearDown(LocalDatabaseService.clearInMemoryStoreForTesting);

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

    test('client activates only an approved local transfer and persists Host role',
        () async {
      // AUD-T01C-W20-004 seeds the already-approved precondition locally; it
      // does not claim that a remote host approved or accepted the transfer.
      final client = await _readyW20Store(role: DeviceRole.client);
      addTearDown(LocalDatabaseService.clearInMemoryStoreForTesting);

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

      final reloaded = AppStore();
      await reloaded.runtime.initialize();
      expect(reloaded.runtime.identity.deviceRole, DeviceRole.host);
      expect(reloaded.runtime.identity.hostDeviceId, isEmpty);
    });

    test('device suspension, wipe-pending, and deletion transitions persist independently by device',
        () async {
      await _readyW20Store(role: DeviceRole.host);
      addTearDown(LocalDatabaseService.clearInMemoryStoreForTesting);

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

      final reloaded = AppStore();
      await reloaded.runtime.initialize();
      expect(SyncDeviceAccessStore.isDeleted('device-A'), isTrue);
      expect(SyncDeviceAccessStore.isSuspended('device-B'), isTrue);
    });
  });
}
