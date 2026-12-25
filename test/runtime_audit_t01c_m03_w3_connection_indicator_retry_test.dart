import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 periodic LAN indicator retry recovers after one failed health read',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      ))!;
      final server = await tester.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      );
      expect(server, isNotNull);
      final httpServer = server!;
      var requestCount = 0;
      httpServer.listen((request) async {
        requestCount++;
        if (requestCount == 1) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          await request.response.close();
          return;
        }
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(<String, Object?>{
            'ok': true,
            'mode': 'host',
            'deviceId': 'm03-retry-host',
            'pending': 0,
            'generatedAt': DateTime.utc(2026, 4, 1).toIso8601String(),
          }));
        await request.response.close();
      });
      addTearDown(() async {
        await httpServer.close(force: true);
        await fixture.close();
      });

      final settings = LanSyncSettings(
        host: InternetAddress.loopbackIPv4.address,
        port: httpServer.port,
        autoSyncEnabled: false,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'M03-loopback-indicator-retry-secret',
      );
      await settings.save();
      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
      );
      final settingsBefore = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('lan_sync_settings_v2'),
        ],
      ).getSingle();

      await tester.pumpWidget(
        m03App(Scaffold(
          body: HostConnectionIndicator(store: fixture.store),
        )),
      );
      await tester.pumpAndSettle();
      expect(requestCount, 1);

      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();

      expect(requestCount, 2);
      final tr = AppLocalizations.of(
        tester.element(find.byType(HostConnectionIndicator)),
      );
      final indicator = tester.widget<PopupMenuButton<void>>(
        find.byType(PopupMenuButton<void>),
      );
      expect(indicator.tooltip, contains(tr.text('connection_state_active')));
      final settingsAfter = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('lan_sync_settings_v2'),
        ],
      ).getSingle();
      expect(settingsAfter.read<String>('value'),
          settingsBefore.read<String>('value'));
    },
  );
}
