import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M03 suspend remote failure leaves local device suspension',
      (tester) async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    m03UseWideView(tester);
    const clientId = 'm03-w2-suspend-remote-failure-client';
    const clientToken = 'm03-w2-suspend-remote-failure-token';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requestSeen = Completer<void>();
    final requests = <Map<String, dynamic>>[];
    final responseCodes = <int>[];
    server.listen((request) async {
      if (request.uri.path == '/api/sync/device-suspend') {
        requests.add(jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>);
        request.response.statusCode = HttpStatus.serviceUnavailable;
        request.response.write('fixture direct control failure');
        responseCodes.add(request.response.statusCode);
        await request.response.close();
        if (!requestSeen.isCompleted) requestSeen.complete();
        return;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.write('{}');
      await request.response.close();
    });
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      jsonEncode({'accountToken': 'm03-w2-control-token'}),
    );
    await VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'http://127.0.0.1:${server.port}',
    ).save();
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      hostRegistry: const <String, HostRegistryDevice>{
        clientId: HostRegistryDevice(
          clientDeviceId: clientId,
          deviceToken: clientToken,
          deviceName: 'M03 remote failure fixture client',
        ),
      },
    ).save();

    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('suspend')).first);
    await tester.runAsync(
      () => requestSeen.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();

    expect(requests, hasLength(1));
    expect(responseCodes, <int>[HttpStatus.serviceUnavailable]);
    expect(requests.single, {
      'storeId': fixture.store.runtime.identity.storeId,
      'branchId': fixture.store.runtime.identity.branchId,
      'deviceId': clientId,
      'suspended': true,
    });
    expect(SyncDeviceAccessStore.isSuspended(clientId), isTrue);
    final rows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).getSingle();
    expect(rows.read<String>('value'), contains(clientId));
  });
}
