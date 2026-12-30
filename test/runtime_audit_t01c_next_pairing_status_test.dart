import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_r17_a05_w3_aux077_permissions_test.dart' as permissions;
import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Direct pairing status route did not update its receiver state');
}

void main() {
  permissions.main();

  test(
    'AUD-T01C-NEXT-A04-AUX-077 status polling rejects stale overlap and retains state on transport failure',
    () {
      final source = File(
        'lib/features/settings/settings_page_sync_pairing_actions.dart',
      ).readAsStringSync();
      final refresh = source.substring(
        source.indexOf('Future<void> _refreshDirectPairingStatus()'),
        source.indexOf('Future<void> _adoptConsumedDirectPairingDevice('),
      );
      expect(refresh, contains('_directPairingStatusInFlight'));
      expect(refresh, contains('_directPairingStatusGeneration'));
      expect(refresh, contains('code != _latestDirectPairingCode.trim()'));
      expect(refresh, contains('pairingCodeStatus(settings, code)'));
      expect(refresh, contains('catch (_)'));
      expect(
        refresh,
        contains('state retained'),
      );
    },
  );

  test(
    'AUD-T01C-NEXT-A04-AUX-077 status uses scoped active Host authority readback',
    () async {
      final fixture = await M03Fixture.open(role: DeviceRole.host);
      addTearDown(fixture.close);
      final requests = <http.Request>[];
      final firstResponse = Completer<http.Response>();
      final service = DirectControlPlaneService(
        fixture.store,
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'status': 'consumed',
              'expiresAt': '2026-12-31T00:00:00Z',
              'claimedAt': '2026-12-30T00:00:00Z',
              'claimedByDeviceId': 'paired-client-01',
              'storeId': fixture.store.runtime.identity.storeId,
              'branchId': fixture.store.runtime.identity.branchId,
              'hostDeviceId': fixture.store.runtime.identity.deviceId,
              'transport': 'direct',
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }),
      );
      addTearDown(service.dispose);
      final eventCountBefore = await fixture.database
          .customSelect('SELECT COUNT(*) AS count FROM sync_events')
          .getSingle();

      final result = await service.pairingCodeStatus(
        VpsControlPlaneSettings(
          enabled: true,
          apiBaseUrl: 'https://pairing-status.invalid',
        ),
        'one-time-pairing-code',
      );

      expect(result.ok, isTrue);
      expect(result.status, 'consumed');
      expect(result.claimedByDeviceId, 'paired-client-01');
      expect(result.claimedDeviceToken, isEmpty);
      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(
        requests.single.url.toString(),
        'https://pairing-status.invalid/api/sync/pairing/status',
      );
      expect(
        jsonDecode(requests.single.body),
        <String, String>{
          'storeId': fixture.store.runtime.identity.storeId,
          'branchId': fixture.store.runtime.identity.branchId,
          'code': 'one-time-pairing-code',
        },
      );
      final eventCountAfter = await fixture.database
          .customSelect('SELECT COUNT(*) AS count FROM sync_events')
          .getSingle();
      expect(
        eventCountAfter.read<int>('count'),
        eventCountBefore.read<int>('count'),
      );
    },
  );

  testWidgets(
    'AUD-T01C-NEXT-A04-AUX-077 consumed status updates the mounted Host registry once',
    (tester) async {
      final fixture = await M03Fixture.open(role: DeviceRole.host);
      addTearDown(fixture.close);
      const code = 'AUX077-STATUS-ONE-TIME';
      const clientId = 'aux077-paired-client';
      final expiresAt = DateTime.now().add(const Duration(hours: 1));
      await LocalDatabaseService.setString('direct_pairing_code_v1', code);
      await LocalDatabaseService.setString(
        'direct_pairing_expires_at_v1',
        expiresAt.toIso8601String(),
      );
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://pairing-status.invalid',
      ).save();
      final requests = <http.Request>[];

      await http.runWithClient(() async {
        await tester.pumpWidget(
          m03App(
            SettingsPage(
              store: fixture.store,
              themeMode: ThemeMode.light,
              onLocaleChanged: (_) {},
              onThemeModeChanged: (_) {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        final tr = AppLocalizations.of(
          tester.element(find.byType(SettingsPage)),
        );
        final syncNav = find.text(tr.text('sync')).first;
        await tester.ensureVisible(syncNav);
        await tester.tap(syncNav);
        await tester.pump(const Duration(seconds: 1));
        await _waitFor(tester, () => requests.length == 1);
        expect(LanSyncSettings.load().hostRegistry.containsKey(clientId), isFalse);
        await tester.pump(const Duration(seconds: 5));
        expect(requests, hasLength(1));
        firstResponse.complete(
          http.Response(
            '{"ok":false,"error":"controlled temporary status failure"}',
            503,
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(LanSyncSettings.load().hostRegistry.containsKey(clientId), isFalse);
        await tester.pump(const Duration(seconds: 5));
        await _waitFor(
          tester,
          () => LanSyncSettings.load()
              .hostRegistry
              .containsKey(clientId),
        );
        expect(requests, hasLength(2));
        expect(LanSyncSettings.load().hostRegistry[clientId], isNotNull);
        expect(
          LanSyncSettings.load().hostRegistry[clientId]!.hostDeviceId,
          fixture.store.sync.deviceId,
        );
        expect(
          fixture.store.runtime.identity.deviceRole,
          DeviceRole.host,
        );
      }, () => MockClient((request) async {
        requests.add(request);
        expect(request.url.path, '/api/sync/pairing/status');
        expect(
          (jsonDecode(request.body) as Map<String, dynamic>)['code'],
          code,
        );
        if (requests.length == 1) return firstResponse.future;
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'status': 'consumed',
            'expiresAt': expiresAt.toIso8601String(),
            'claimedAt': DateTime.now().toIso8601String(),
            'claimedByDeviceId': clientId,
            'storeId': fixture.store.runtime.identity.storeId,
            'branchId': fixture.store.runtime.identity.branchId,
            'hostDeviceId': fixture.store.sync.deviceId,
            'transport': 'direct',
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }));
    },
  );
}
