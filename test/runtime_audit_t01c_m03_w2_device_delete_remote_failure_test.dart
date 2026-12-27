import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('SYS-025 failed remote revoke leaves durable wipe pending state',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    const deviceId = 'm03-w2-delete-failure-peer';
    const deviceToken = 'm03-w2-delete-failure-token';
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      jsonEncode(<String, Object?>{'accountToken': 'm03-delete-failure-token'}),
    );
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      pairedDevices: const <String, String>{deviceId: deviceToken},
      hostRegistry: const <String, HostRegistryDevice>{
        deviceId: HostRegistryDevice(
          clientDeviceId: deviceId,
          deviceToken: deviceToken,
          deviceName: 'M03 remote delete failure peer',
        ),
      },
    ).save();
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w2-delete-failure-admin',
        fullName: 'M03 delete failure manager',
        username: 'm03-delete-failure-manager',
        passwordHash: '',
        roleId: 'm03-w2-delete-failure-admin',
      ),
      currentRole: 'm03-w2-delete-failure-admin',
      permissions: const <String>{
        AppPermission.settingsView,
        AppPermission.syncView,
        AppPermission.syncManage,
      },
      rememberLogin: false,
    );
    await VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'https://m03-direct-delete-failure.example',
    ).save();

    final requests = <http.Request>[];
    final responseCodes = <int>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET' &&
          request.url.path == '/api/sync/devices') {
        return http.Response('{"devices":[]}', 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/api/sync/device-revoke') {
        responseCodes.add(HttpStatus.serviceUnavailable);
        return http.Response('control plane unavailable',
            HttpStatus.serviceUnavailable);
      }
      return http.Response('unexpected request', 404);
    });

    m03UseWideView(tester);
    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('sync_monitoring_diagnostics')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, tr.text('delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
      await tester.pumpAndSettle();

      final delete = requests.singleWhere((request) =>
          request.method == 'POST' &&
          request.url.path == '/api/sync/device-revoke');
      expect(jsonDecode(delete.body), containsPair('deviceId', deviceId));
      expect(responseCodes, <int>[HttpStatus.serviceUnavailable]);
      expect(LanSyncSettings.load().hostRegistry.containsKey(deviceId), isTrue);
      expect(LanSyncSettings.load().pairedDevices.containsKey(deviceId), isTrue);
      expect(SyncDeviceAccessStore.wipePendingDeviceIds(), contains(deviceId));
      expect(SyncDeviceAccessStore.deletedDeviceIds(), isNot(contains(deviceId)));
      expect(SyncDeviceAccessStore.wipePendingTokenMatches(deviceId, deviceToken),
          isTrue);
      final settingsRows = await fixture.database.customSelect(
        'SELECT key, value FROM settings WHERE key IN (?, ?, ?, ?)',
        variables: const <Variable<Object>>[
          Variable.withString(LanSyncSettings.storageKey),
          Variable.withString('sync_monitoring_wipe_pending_devices_v1'),
          Variable.withString('sync_monitoring_suspended_devices_v1'),
          Variable.withString('sync_monitoring_wipe_pending_device_tokens_v1'),
        ],
      ).get();
      final persisted = <String, String>{
        for (final row in settingsRows)
          row.read<String>('key'): row.read<String>('value'),
      };
      final lan = jsonDecode(persisted[LanSyncSettings.storageKey]!)
          as Map<String, dynamic>;
      expect((lan['pairedDevices'] as Map).containsKey(deviceId), isTrue);
      expect((lan['hostRegistry'] as Map).containsKey(deviceId), isTrue);
      expect(
        jsonDecode(persisted['sync_monitoring_wipe_pending_devices_v1']!)
            as List,
        contains(deviceId),
      );
      expect(
        jsonDecode(
          persisted['sync_monitoring_wipe_pending_device_tokens_v1']!,
        ),
        containsPair(deviceId, deviceToken),
      );
      expect(
        jsonDecode(persisted['sync_monitoring_suspended_devices_v1']!),
        isNot(contains(deviceId)),
      );
    }, () => client);
  });
}
