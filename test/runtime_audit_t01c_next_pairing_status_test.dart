import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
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

Future<Map<String, String?>> _readLanRegistryRows(M03Fixture fixture) async {
  await LocalDatabaseService.flushPendingWrites();
  final result = <String, String?>{};
  for (final table in <String>['settings', 'local_key_values']) {
    final row = await fixture.database.customSelect(
      'SELECT value FROM $table WHERE key = ?',
      variables: <Variable<Object>>[
        Variable<String>(LanSyncSettings.storageKey),
      ],
    ).getSingleOrNull();
    result[table] = row?.read<String>('value');
  }
  return result;
}

http.Response _consumedStatus(M03Fixture fixture, String clientId) =>
    http.Response(
      jsonEncode(<String, Object?>{
        'ok': true,
        'status': 'consumed',
        'expiresAt': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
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

Future<void> _mountSyncSettings(WidgetTester tester, M03Fixture fixture) async {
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
  final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
  final syncNav = find.text(tr.text('sync')).first;
  await tester.ensureVisible(syncNav);
  await tester.tap(syncNav);
  await tester.pump(const Duration(milliseconds: 100));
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
    'AUD-T01C-NEXT-A04-AUX-077 late registry fault preserves preimage and retry updates once',
    (tester) async {
      final fixture = await M03Fixture.open(role: DeviceRole.host);
      addTearDown(fixture.close);
      const code = 'AUX077-STATUS-ONE-TIME';
      const clientId = 'aux077-paired-client';
      const unrelatedId = 'aux077-unrelated-client';
      final expiresAt = DateTime.now().add(const Duration(hours: 1));
      await LanSyncSettings.load().withDirectPairedHostRegistryDevice(
        hostDeviceId: fixture.store.sync.deviceId,
        clientDeviceId: unrelatedId,
        deviceName: 'Unrelated existing Client',
        pairedAt: DateTime.utc(2026, 8, 22),
      ).save();
      final unrelatedBefore = LanSyncSettings.load().hostRegistry[unrelatedId]!.toJson();
      await LocalDatabaseService.setString('direct_pairing_code_v1', code);
      await LocalDatabaseService.setString(
        'direct_pairing_expires_at_v1',
        expiresAt.toIso8601String(),
      );
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://pairing-status.invalid',
      ).save();
      SyncDiagnosticsLog.clear();
      final requests = <http.Request>[];
      final firstResponse = Completer<http.Response>();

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
        final showCode = find.text(tr.text('show_code'));
        await tester.tap(showCode.first);
        await tester.pump(const Duration(milliseconds: 100));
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
        final registryBeforeFault = LanSyncSettings.load().toJson();
        final durableRegistryBeforeFault = await _readLanRegistryRows(fixture);
        await fixture.database.customStatement('''
          CREATE TEMP TRIGGER aux077_registry_write_fault
          BEFORE INSERT ON settings
          WHEN NEW.key = 'lan_sync_settings_v2'
          BEGIN SELECT RAISE(ABORT, 'AUX-077 registry write fault'); END
        ''');
        await tester.pump(const Duration(seconds: 5));
        await _waitFor(
          tester,
          () => SyncDiagnosticsLog.lines.value.any(
            (line) => line.contains('PAIRING_STATUS') && line.contains('state retained'),
          ),
        );
        await _waitFor(
          tester,
          () => requests.length == 2,
        );
        expect(LanSyncSettings.load().toJson(), registryBeforeFault);
        expect(LanSyncSettings.load().hostRegistry.containsKey(clientId), isFalse);
        expect(await _readLanRegistryRows(fixture), durableRegistryBeforeFault);
        await fixture.database.customStatement(
          'DROP TRIGGER IF EXISTS aux077_registry_write_fault',
        );
        await tester.pump(const Duration(seconds: 5));
        await _waitFor(
          tester,
          () => LanSyncSettings.load()
              .hostRegistry
              .containsKey(clientId),
        );
        expect(requests, hasLength(3));
        expect(LanSyncSettings.load().hostRegistry[clientId], isNotNull);
        await tester.pump();
        expect(find.text(tr.text('pairing_status_consumed')), findsOneWidget);
        expect(
          LanSyncSettings.load().hostRegistry[clientId]!.hostDeviceId,
          fixture.store.sync.deviceId,
        );
        final durableRegistry = await _readLanRegistryRows(fixture);
        for (final value in durableRegistry.values) {
          final registry = jsonDecode(value!)['hostRegistry'] as Map;
          expect(registry.keys, unorderedEquals([unrelatedId, clientId]));
          expect(registry[unrelatedId], unrelatedBefore);
          expect(registry[clientId]['hostDeviceId'], fixture.store.sync.deviceId);
        }
        expect(LanSyncSettings.load().hostRegistry[unrelatedId]!.toJson(),
            unrelatedBefore);
        expect(LanSyncSettings.load().hostRegistry.keys,
            unorderedEquals([unrelatedId, clientId]));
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

  testWidgets(
    'AUD-T01C-NEXT-A04-AUX-077 expired and disposed polling replies cannot mutate the Host registry',
    (tester) async {
      final fixture = await M03Fixture.open(role: DeviceRole.host);
      addTearDown(fixture.close);
      final firstResponse = Completer<http.Response>();
      final secondResponse = Completer<http.Response>();
      final requests = <http.Request>[];
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://pairing-status.invalid',
      ).save();
      await LocalDatabaseService.setString(
        'direct_pairing_code_v1',
        'AUX077-EXPIRES-IN-FLIGHT',
      );
      await LocalDatabaseService.setString(
        'direct_pairing_expires_at_v1',
        DateTime.now().add(const Duration(milliseconds: 1500)).toIso8601String(),
      );

      await http.runWithClient(() async {
        await _mountSyncSettings(tester, fixture);
        await tester.pump(const Duration(seconds: 1));
        await _waitFor(tester, () => requests.length == 1);
        await tester.pump(const Duration(seconds: 1));
        expect(
          LanSyncSettings.load().hostRegistry.containsKey('stale-client'),
          isFalse,
        );
        firstResponse.complete(_consumedStatus(fixture, 'stale-client'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          LanSyncSettings.load().hostRegistry.containsKey('stale-client'),
          isFalse,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await LocalDatabaseService.setString(
          'direct_pairing_code_v1',
          'AUX077-DISPOSED-IN-FLIGHT',
        );
        await LocalDatabaseService.setString(
          'direct_pairing_expires_at_v1',
          DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
        );
        await _mountSyncSettings(tester, fixture);
        await tester.pump(const Duration(seconds: 1));
        await _waitFor(tester, () => requests.length == 2);
        await tester.pumpWidget(const SizedBox.shrink());
        secondResponse.complete(_consumedStatus(fixture, 'disposed-client'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          LanSyncSettings.load().hostRegistry.containsKey('disposed-client'),
          isFalse,
        );
      }, () => MockClient((request) async {
        requests.add(request);
        return requests.length == 1 ? firstResponse.future : secondResponse.future;
      }));
    },
  );
}
