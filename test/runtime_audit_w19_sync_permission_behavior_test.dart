import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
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
}
