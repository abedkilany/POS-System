import 'dart:convert';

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

  testWidgets(
    'permanent device delete updates the host registry and Direct control plane',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const deviceId = 'm03-w1-delete-cross-module-peer';
      const deviceToken = 'm03-w1-delete-cross-module-token';
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        jsonEncode(<String, Object?>{'accountToken': 'm03-account-token'}),
      );
      final lanBefore = LanSyncSettings.load().copyWith(
        hostModeEnabled: true,
        setupComplete: true,
        mode: LanSyncDeviceMode.host,
        pairedDevices: const <String, String>{deviceId: deviceToken},
        hostRegistry: const <String, HostRegistryDevice>{
          deviceId: HostRegistryDevice(
            clientDeviceId: deviceId,
            deviceToken: deviceToken,
            deviceName: 'M03 cross-module peer',
          ),
        },
      );
      await lanBefore.save();
      await SyncDeviceAccessStore.markWipePending(
        deviceId,
        deviceToken: deviceToken,
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w1-device-delete-admin',
          fullName: 'M03 device delete manager',
          username: 'm03-device-delete-manager',
          passwordHash: '',
          roleId: 'm03-w1-device-delete-admin',
        ),
        currentRole: 'm03-w1-device-delete-admin',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
          AppPermission.syncManage,
        },
        rememberLogin: false,
      );
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://m03-direct-delete.example',
      ).save();

      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET' &&
            request.url.path == '/api/sync/devices') {
          return http.Response('{"devices":[]}', 200);
        }
        if (request.method == 'DELETE' &&
            request.url.path == '/api/sync/devices') {
          return http.Response('{"ok":true}', 200);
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
        await tester.tap(
          find.widgetWithText(TextButton, tr.text('permanent_delete')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, tr.text('permanent_delete')),
        );
        await tester.pumpAndSettle();

        final deleteRequest = requests.singleWhere(
          (request) => request.method == 'DELETE',
        );
        expect(deleteRequest.url.path, '/api/sync/devices');
        expect(
          jsonDecode(deleteRequest.body),
          containsPair('deviceId', deviceId),
        );
        expect(
          LanSyncSettings.load().hostRegistry.containsKey(deviceId),
          isFalse,
        );
        expect(
          LanSyncSettings.load().pairedDevices.containsKey(deviceId),
          isFalse,
        );
        expect(SyncDeviceAccessStore.deletedDeviceIds(), contains(deviceId));
        expect(
          SyncDeviceAccessStore.wipePendingDeviceIds(),
          isNot(contains(deviceId)),
        );
      }, () => client);
    },
  );
}
