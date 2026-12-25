import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('SYS-025 overlapping device revoke taps send two requests',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    const deviceId = 'm03-w2-revoke-concurrency-peer';
    const deviceToken = 'm03-w2-revoke-concurrency-token';
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      jsonEncode(<String, Object?>{
        'accountToken': 'm03-revoke-concurrency-token',
      }),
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
          deviceName: 'M03 revoke concurrency peer',
        ),
      },
    ).save();
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w2-revoke-concurrency-admin',
        fullName: 'M03 revoke concurrency manager',
        username: 'm03-revoke-concurrency-manager',
        passwordHash: '',
        roleId: 'm03-w2-revoke-concurrency-admin',
      ),
      currentRole: 'm03-w2-revoke-concurrency-admin',
      permissions: const <String>{
        AppPermission.settingsView,
        AppPermission.syncView,
        AppPermission.syncManage,
      },
      rememberLogin: false,
    );

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    await VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'http://127.0.0.1:${server.port}',
    ).save();
    final firstSeen = Completer<void>();
    final secondSeen = Completer<void>();
    final bothResponded = Completer<void>();
    final releaseFirst = Completer<void>();
    final bodies = <Map<String, dynamic>>[];
    final statusCodes = <int>[];
    server.listen((request) async {
      if (request.uri.path == '/api/sync/device-revoke') {
        bodies.add(jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>);
        final index = bodies.length;
        if (index == 1) {
          if (!firstSeen.isCompleted) firstSeen.complete();
          await releaseFirst.future;
        } else if (index == 2 && !secondSeen.isCompleted) {
          secondSeen.complete();
        }
        request.response.statusCode = HttpStatus.serviceUnavailable;
        statusCodes.add(request.response.statusCode);
        request.response.write('fixture revoke failure');
        await request.response.close();
        if (statusCodes.length == 2 && !bothResponded.isCompleted) {
          bothResponded.complete();
        }
        return;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.write('{"devices":[]}');
      await request.response.close();
    });

    m03UseWideView(tester);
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

    try {
      await tester.tap(find.widgetWithText(OutlinedButton, tr.text('delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
      await tester.pump();
      await tester.runAsync(
        () => firstSeen.future.timeout(const Duration(seconds: 5)),
      );
      await tester.tap(find.widgetWithText(OutlinedButton, tr.text('delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
      await tester.pump();
      await tester.runAsync(
        () => secondSeen.future.timeout(const Duration(seconds: 5)),
      );
    } finally {
      if (!releaseFirst.isCompleted) releaseFirst.complete();
    }
    await tester.runAsync(
      () => bothResponded.future.timeout(const Duration(seconds: 5)),
    );

    expect(bodies, hasLength(2));
    expect(bodies.map((body) => body['deviceId']), <String>[deviceId, deviceId]);
    expect(statusCodes, <int>[
      HttpStatus.serviceUnavailable,
      HttpStatus.serviceUnavailable,
    ]);
    expect(SyncDeviceAccessStore.wipePendingDeviceIds(), contains(deviceId));
  });
}
