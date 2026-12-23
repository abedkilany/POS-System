import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

void main() {
  test('sync-view-only session cannot persist Direct sync configuration',
      () async {
    final directory = await Directory.systemTemp.createTemp('audit-w19-perm-');
    final db = VentioDriftDatabase(NativeDatabase(File(
        '${directory.path}${Platform.pathSeparator}sync-permission.sqlite')));
    await db.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(db);
    final identity = AppIdentity.defaults(
      deviceId: 'DV-W19-SYNC-HOST',
      platform: AppPlatformType.web,
    ).copyWith(
      storeId: 'ST-W19-SYNC',
      branchId: 'BR-W19-SYNC',
      deviceId: 'DV-W19-SYNC-HOST',
      deviceName: 'W19 sync permission fixture',
      deviceRole: DeviceRole.host,
      syncMode: SyncMode.localOnly,
      activeSyncTransport: 'local',
    );
    await LocalDatabaseService.setString(
        'app_identity_v1', jsonEncode(identity.toJson()));
    await LocalDatabaseService.flushPendingWrites();
    final store = AppStore();
    await store.runtime.initialize();

    try {
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w19-sync-viewer',
          fullName: 'W19 sync viewer',
          username: 'w19-sync-viewer',
          passwordHash: '',
          roleId: 'w19-sync-view-only',
          extraPermissions: <String>{AppPermission.syncView},
        ),
        currentRole: 'w19-sync-view-only',
        permissions: <String>{AppPermission.syncView},
        rememberLogin: false,
      );
      await const DirectSyncSettings(
        apiBaseUrl: 'https://previous-config.example.invalid',
        peerDeviceId: 'DV-W19-SYNC-HOST',
      ).save();
      final identityBefore =
          LocalDatabaseService.getString('app_identity_v1');
      final settingsBefore =
          LocalDatabaseService.getString(DirectSyncSettings.storageKey);
      final proposed = store.runtime.identity.copyWith(
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
      );

      expect(store.security.hasPermission(AppPermission.syncManage), isFalse);
      await expectLater(
        store.sync.updateAppIdentityLocalOnly(
          proposed,
          source: 'sync settings save',
        ),
        throwsA(isA<StateError>()),
      );

      expect(store.runtime.identity.activeSyncTransportNormalized, 'local');
      expect(
          LocalDatabaseService.getString('app_identity_v1'), identityBefore);
      expect(LocalDatabaseService.getString(DirectSyncSettings.storageKey),
          settingsBefore);
      expect(DirectSyncSettings.load().apiBaseUrl,
          'https://previous-config.example.invalid');
    } finally {
      store.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });

  test('sync manager saves Direct transport and bootstrap settings together',
      () async {
    final directory = await Directory.systemTemp.createTemp('audit-w19-save-');
    final db = VentioDriftDatabase(NativeDatabase(File(
        '${directory.path}${Platform.pathSeparator}sync-settings.sqlite')));
    await db.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(db);
    final identity = AppIdentity.defaults(
      deviceId: 'DV-W19-SYNC-HOST',
      platform: AppPlatformType.windows,
    ).copyWith(
      storeId: 'ST-W19-SYNC',
      branchId: 'BR-W19-SYNC',
      deviceId: 'DV-W19-SYNC-HOST',
      deviceName: 'W19 sync settings fixture',
      deviceRole: DeviceRole.host,
      syncMode: SyncMode.localOnly,
      activeSyncTransport: 'local',
    );
    await LocalDatabaseService.setString(
        'app_identity_v1', jsonEncode(identity.toJson()));
    await LocalDatabaseService.flushPendingWrites();
    final store = AppStore();
    await store.runtime.initialize();

    try {
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w19-sync-manager',
          fullName: 'W19 sync manager',
          username: 'w19-sync-manager',
          passwordHash: '',
          roleId: 'w19-sync-manager',
          extraPermissions: <String>{AppPermission.syncManage},
        ),
        currentRole: 'w19-sync-manager',
        permissions: <String>{AppPermission.syncManage},
        rememberLogin: false,
      );
      final proposed = store.runtime.identity.copyWith(
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
      );
      await store.sync.updateAppIdentityLocalOnly(
        proposed,
        source: 'sync settings save',
      );
      await DirectSyncSettings.load()
          .copyWith(
            apiBaseUrl: 'https://local-sync-admin.example.invalid',
            peerDeviceId: store.sync.deviceId,
            setupComplete: true,
            autoSyncEnabled: true,
          )
          .save();

      final identitySaved = jsonDecode(
              LocalDatabaseService.getString('app_identity_v1')!)
          as Map<String, dynamic>;
      final settings = DirectSyncSettings.load();
      expect(store.runtime.identity.activeSyncTransportNormalized, 'direct');
      expect(identitySaved['syncMode'], 'directConnected');
      expect(identitySaved['activeSyncTransport'], 'direct');
      expect(settings.apiBaseUrl, 'https://local-sync-admin.example.invalid');
      expect(settings.peerDeviceId, 'DV-W19-SYNC-HOST');
      expect(settings.setupComplete, isTrue);
      expect(settings.isConfigured, isTrue);
      final syncState = SyncDeviceStateStore.load(store.runtime.identity);
      expect(syncState.activeTransport, 'direct');
      expect(syncState.deviceId, 'DV-W19-SYNC-HOST');
      expect(syncState.storeId, 'ST-W19-SYNC');
      final rows = await db.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[
          Variable<String>(DirectSyncSettings.storageKey),
        ],
      ).get();
      expect(rows, hasLength(1));
      expect(
        DirectSyncSettings.fromJson(
                jsonDecode(rows.single.read<String>('value'))
                    as Map<String, dynamic>)
            .peerDeviceId,
        'DV-W19-SYNC-HOST',
      );
    } finally {
      store.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
