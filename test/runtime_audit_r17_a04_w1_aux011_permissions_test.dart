import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'R17-A04-W1-03 AUX-011.permissions allows configured background sync without manual sync permission',
    () async {
      final app = _library('lib/app_split_01.dart');
      final startup = _method(app, 'Future<void> _startSyncAfterLogin()');
      final logout = _method(app, 'Future<void> _stopSyncForLogout()');
      final lanController = _library(
        'lib/core/sync_unified/unified_auto_sync_controller.dart',
      );
      final runClientSync = _method(
        lanController,
        'Future<void> runClientSync() async',
      );
      final syncSettings = _library(
        'lib/features/settings/settings_page_sync_operations.dart',
      );
      final manualSync = _method(
        syncSettings,
        'Future<void> _syncNow() => _run(() async',
      );
      final configuration = _library(
        'lib/features/settings/settings_page_sync_configuration.dart',
      );
      final saveSettings = _method(
        configuration,
        'Future<void> _saveSyncSettings() => _run(() async',
      );

      // The auto controller has no foreground user actor. Startup binds its
      // lifetime to an authenticated session, while logout stops both loops.
      expect(startup, contains('_store.security.activeUser == null) return'));
      expect(
        startup.indexOf('activeUser == null) return'),
        lessThan(startup.indexOf('_autoSyncController.start()')),
      );
      expect(startup, contains('unawaited(_autoSyncController.start())'));
      expect(logout, contains('await _autoSyncController.stop()'));
      expect(logout, contains('_autoDirectSyncController.stop()'));

      // Background sync is authorized by the selected device role, configured
      // client mode, and auto-sync setting. Human-triggered sync and setting
      // changes remain gated by sync.manage in the settings route.
      expect(runClientSync, contains('_lanAllowedForCurrentRole(settings)'));
      expect(runClientSync, contains('!settings.autoSyncEnabled'));
      expect(runClientSync, contains('!settings.isClient'));
      expect(runClientSync, isNot(contains('security.requirePermission')));
      expect(
        manualSync,
        contains('widget.store.security.requirePermission(AppPermission.syncManage)'),
      );
      expect(
        saveSettings,
        contains('widget.store.security.requirePermission(AppPermission.syncManage)'),
      );

      // A configured background Client has no foreground action to authorize.
      // An authenticated view-only actor cannot manage sync, yet the already
      // configured automatic transport remains allowed to perform its work.
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      addTearDown(fixture.close);
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: true,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'r17-a04-w1-03-restricted-actor',
      ).save();
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a04-w1-03-sync-reader',
          fullName: 'R17 Sync reader',
          username: 'r17-sync-reader',
          passwordHash: '',
          roleId: 'r17-sync-reader-role',
        ),
        currentRole: 'R17 sync reader',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      );

      expect(fixture.store.security.activeUser, isNotNull);
      expect(fixture.store.security.hasPermission(AppPermission.syncManage), isFalse);
      final settingsBefore =
          LocalDatabaseService.getString(LanSyncSettings.storageKey);
      final identityBefore =
          LocalDatabaseService.getString('app_identity_v1');
      expect(
        () => fixture.store.security.requirePermission(AppPermission.syncManage),
        throwsStateError,
      );

      var runnerCalls = 0;
      final controller = UnifiedAutoLanSyncController(
        fixture.store,
        syncRunner: (settings, _) async {
          runnerCalls++;
          expect(settings.isClient, isTrue);
          expect(settings.autoSyncEnabled, isTrue);
          return const UnifiedSyncResult(ok: true, message: 'controlled background run');
        },
      );
      await controller.runClientSync();

      expect(runnerCalls, 1);
      expect(LocalDatabaseService.getString(LanSyncSettings.storageKey), settingsBefore);
      expect(LocalDatabaseService.getString('app_identity_v1'), identityBefore);
    },
  );
}
