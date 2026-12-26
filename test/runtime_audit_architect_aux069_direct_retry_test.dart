import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/core/sync_unified/sync_unified.dart';
import 'package:ventio/features/settings/sync_setup_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Map<String, dynamic> _stable(Map<String, dynamic> value) =>
    Map<String, dynamic>.of(value)..remove('updatedAt');

Future<Map<String, Object?>> _readDurableState(M03Fixture fixture) async {
  await LocalDatabaseService.flushPendingWrites();
  final result = <String, Object?>{};
  for (final key in <String>[
    'app_identity_v1',
    DirectSyncSettings.storageKey,
    'host_authoritative_sync_device_state_v1',
  ]) {
    final row = await fixture.database.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    // Identity and device-state normalize their timestamps on each setup
    // write. Compare every other physical field including cursors and ACKs.
    result[key] = _stable(
        jsonDecode(row.read<String>('value')) as Map<String, dynamic>);
  }
  for (final table in <String>[
    'sales',
    'sale_items',
    'products',
    'journal_entries',
    'journal_lines',
    'sync_events',
    'pending_sync_changes',
    'sync_queue',
  ]) {
    final rows = await fixture.database
        .customSelect('SELECT * FROM $table ORDER BY id')
        .get();
    result[table] = rows.map((row) => row.data).toList();
  }
  return result;
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 400; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (condition()) return;
    await tester.runAsync(() => Future<void>.delayed(
        const Duration(milliseconds: 10)));
  }
  fail('Direct pairing attempt did not reach its expected outcome');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUD-T01C-ARCH-AUX069 failed Direct bootstrap rolls back and rejects replay without duplicate durable state',
    (tester) async {
      m03UseWideView(tester);
      late M03Fixture fixture;
      AppIdentity? baseline;
      final requests = <http.Request>[];
      final claims = <Map<String, dynamic>>[];
      final provisional = <Map<String, dynamic>>[];
      final consumed = <String>{};
      final registrations = <String, String>{};
      var doneCalls = 0;
      const firstCode = 'AUDITRETRY000001';
      const nextCode = 'AUDITRETRY000002';

      // Model the documented server contract: single-use claim, stable
      // (store, branch, device) registration key, and same-code rejection.
      // We use the actual Direct pairing adapter, not the retired relay.
      // No WebRTC or real server is contacted: the supported ICE configuration
      // request fails before peer establishment and initial snapshot import.
      Future<http.Response> respond(http.Request request) async {
        requests.add(request);
        final before = baseline;
        if (before == null) {
          return http.Response('{"ok":false,"error":"unexpected startup call"}', 500);
        }
        if (request.url.path == '/api/sync/pairing/claim') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          claims.add(body);
          final code = body['code'] as String;
          if (!consumed.add(code)) {
            return http.Response(
              '{"ok":false,"error":"Pairing code expired or already used. Ask the Host device for a new code."}',
              409,
            );
          }
          final key = '${before.storeId}/${before.branchId}/${body['deviceId']}';
          final token = 'm03-provisional-${consumed.length}';
          registrations[key] = token;
          return http.Response(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': before.storeId,
            'branchId': before.branchId,
            'hostDeviceId': before.hostDeviceId,
            'deviceId': body['deviceId'],
            'deviceToken': token,
            'transport': 'direct',
          }), 200, headers: {'content-type': 'application/json'});
        }
        if (request.url.path == '/api/sync/ice-config') {
          provisional.add(<String, dynamic>{
            'identity': fixture.store.runtime.identity.toJson(),
            'settings': DirectSyncSettings.load().toJson(),
            'headers': Map<String, String>.of(request.headers),
          });
          return http.Response('{"ok":false,"error":"isolated ICE failure"}', 500);
        }
        return http.Response('{"ok":false,"error":"unexpected endpoint"}', 500);
      }

      await http.runWithClient(() async {
        fixture = (await tester.runAsync(() => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.localOnly,
        )))!;
        await tester.runAsync(() async {
          // A known unconfigured Direct route and a stable client identity.
          await const DirectSyncSettings(
            apiBaseUrl: 'https://pairing.invalid',
            peerDeviceId: '',
            setupComplete: false,
            autoSyncEnabled: false,
            stunServer: 'stun:pairing.invalid:3478',
          ).save();
          final current = fixture.store.runtime.identity;
          await fixture.store.runtime.updateIdentityDuringSetup(
            current.copyWith(
              syncMode: SyncMode.localOnly,
              activeSyncTransport: 'local',
            ),
          );
        });
        baseline = fixture.store.runtime.identity;
        final before = baseline!;
        expect(before.isClient, isTrue);
        expect(before.hostDeviceId, isNotEmpty);
        expect(before.deviceToken, isNotEmpty);
        final settingsBefore = DirectSyncSettings.load().toJson();
        final durableBefore = (await tester.runAsync(
            () => _readDurableState(fixture)))!;
        await tester.pumpWidget(m03App(SyncSetupPage(
          store: fixture.store,
          onDone: () async { doneCalls++; },
        )));
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(
            tester.element(find.byType(SyncSetupPage)));
        final codeField = find.byWidgetPredicate((widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('direct_pairing_code'));
        final button = find.widgetWithText(
            FilledButton, tr.text('connect_to_store'));

        Future<void> attempt(String code, String expectedMessage) async {
          await tester.ensureVisible(codeField);
          await tester.enterText(codeField, code);
          tester.testTextInput.hide();
          await tester.pump();
          await tester.ensureVisible(button);
          await tester.tap(button);
          await _waitFor(tester, () =>
              SyncDiagnosticsLog.lines.value.any(
                  (line) => line.contains(expectedMessage)) &&
              button.evaluate().length == 1 &&
              tester.widget<FilledButton>(button).onPressed != null);
          // Wait for exact durable preimage, not merely a log indication.
          expect(_stable(fixture.store.runtime.identity.toJson()),
              _stable(before.toJson()));
          expect(DirectSyncSettings.load().toJson(), settingsBefore);
          expect(await tester.runAsync(() => _readDurableState(fixture)),
              durableBefore);
          expect(doneCalls, 0);
          expect(tester.takeException(), isNull);
        }

        await attempt(firstCode,
            'provisional bootstrap rolled back after failed snapshot');
        expect(claims, hasLength(1));
        expect(provisional, hasLength(2)); // real adapter retries session setup
        expect(registrations, hasLength(1));

        // The same single-use code is rejected, so no second bootstrap is
        // created and no snapshot path or local writes are repeated.
        await attempt(firstCode, 'claim rejected status=409');
        expect(claims, hasLength(2));
        expect(provisional, hasLength(2));
        expect(registrations, hasLength(1));

        // A fresh code may retry the business intent; the same device is
        // reused and a second failing bootstrap restores the same preimage.
        await attempt(nextCode,
            'provisional bootstrap rolled back after failed snapshot');
        expect(claims, hasLength(3));
        expect(provisional, hasLength(4));
        expect(registrations, hasLength(1));
        expect(consumed, {firstCode, nextCode});
        expect(claims.map((body) => body['code']).toList(),
            [firstCode, firstCode, nextCode]);
        expect(claims.map((body) => body['deviceId']).toSet(),
            {before.deviceId});
        expect(claims.map((body) => body['devicePublicKey']).toSet(),
            hasLength(1));
        expect(claims.first['devicePublicKey'], isNotEmpty);
        expect(requests.map((r) => r.url.path).toList(), [
          '/api/sync/pairing/claim',
          '/api/sync/ice-config',
          '/api/sync/ice-config',
          '/api/sync/pairing/claim',
          '/api/sync/pairing/claim',
          '/api/sync/ice-config',
          '/api/sync/ice-config',
        ]);
        expect(requests.every((r) => r.url.host == 'pairing.invalid'), isTrue);
        for (var i = 0; i < provisional.length; i++) {
          final state = provisional[i];
          final identity = state['identity'] as Map<String, dynamic>;
          final settings = state['settings'] as Map<String, dynamic>;
          final headers = state['headers'] as Map<String, String>;
          final expectedToken = i < 2 ? 'm03-provisional-1' : 'm03-provisional-2';
          expect(identity['deviceId'], before.deviceId);
          expect(identity['storeId'], before.storeId);
          expect(identity['branchId'], before.branchId);
          expect(identity['deviceToken'], expectedToken);
          expect(identity['activeSyncTransport'], 'direct');
          expect(settings['peerDeviceId'], before.hostDeviceId);
          expect(settings['setupComplete'], isFalse);
          expect(headers['x-device-token'], expectedToken);
        }
        expect(doneCalls, 0);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(() => UnifiedSyncFactory.disposeDirect(fixture.store));
      }, () => MockClient(respond));
    },
  );
}
