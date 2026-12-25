import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 overlapping LAN indicator refreshes both complete against one Host',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final server = await tester.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      );
      expect(server, isNotNull);
      final httpServer = server!;
      final releaseResponses = Completer<void>();
      addTearDown(() async {
        if (!releaseResponses.isCompleted) releaseResponses.complete();
        await httpServer.close(force: true);
      });
      final bothRequestsArrived = Completer<void>();
      final bothResponsesSent = Completer<void>();
      var requestCount = 0;
      var responseCount = 0;
      httpServer.listen((request) async {
        requestCount++;
        if (request.uri.path != '/health') {
          request.response.statusCode = HttpStatus.notFound;
        }
        if (requestCount == 2) bothRequestsArrived.complete();
        await releaseResponses.future;
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(<String, Object?>{
            'ok': true,
            'mode': 'host',
            'deviceId': 'm03-loopback-host',
            'pending': 0,
            'generatedAt': DateTime.utc(2026, 4, 1).toIso8601String(),
          }));
        await request.response.close();
        responseCount++;
        if (responseCount == 2) bothResponsesSent.complete();
      });

      final settings = LanSyncSettings(
        host: InternetAddress.loopbackIPv4.address,
        port: httpServer.port,
        autoSyncEnabled: false,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'M03-loopback-indicator-secret',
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
      await tester.tap(find.byType(PopupMenuButton<void>));
      await tester.runAsync(() async {
        await bothRequestsArrived.future.timeout(const Duration(seconds: 5));
      });
      expect(requestCount, 2);
      releaseResponses.complete();
      await tester.runAsync(() async {
        await bothResponsesSent.future.timeout(const Duration(seconds: 5));
      });
      await tester.pumpAndSettle();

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
      expect(
        settingsAfter.read<String>('value'),
        settingsBefore.read<String>('value'),
      );
    },
  );
}
