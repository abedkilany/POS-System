import 'dart:async';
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
    'direct_pairing_pending_bootstrap_v1',
  ]) {
    final row = await fixture.database.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    result[key] = _stable(
      jsonDecode(row.read<String>('value')) as Map<String, dynamic>,
    );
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
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Post-claim Direct snapshot did not reach its expected failure outcome');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A04-W3-05 AUX-069 concurrent Connect is excluded during provisional Direct snapshot',
    (tester) async {
      m03UseWideView(tester);
      late M03Fixture fixture;
      AppIdentity? baseline;
      const pairingCode = 'R17W3CONCUR00001';
      final claims = <Map<String, dynamic>>[];
      final registrations = <String, String>{};
      var iceCalls = 0;
      final iceStarted = Completer<void>();
      final releaseIceFailure = Completer<http.Response>();
      var doneCalls = 0;

      Future<http.Response> respond(http.Request request) async {
        if (request.url.path == '/api/sync/pairing/claim') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          claims.add(body);
          final before = baseline!;
          registrations['${before.storeId}/${before.branchId}/${body['deviceId']}'] =
              'r17-provisional-token';
          return http.Response(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': before.storeId,
            'branchId': before.branchId,
            'hostDeviceId': 'r17-w3-aux069-host-device',
            'deviceId': body['deviceId'],
            'deviceToken': 'r17-provisional-token',
            'transport': 'direct',
          }), 200, headers: {'content-type': 'application/json'});
        }
        if (request.url.path == '/api/sync/ice-config') {
          iceCalls += 1;
          if (!iceStarted.isCompleted) iceStarted.complete();
          return releaseIceFailure.future;
        }
        return http.Response(
          '{"ok":false,"error":"unexpected endpoint"}',
          500,
          headers: {'content-type': 'application/json'},
        );
      }

      await http.runWithClient(() async {
        fixture = (await tester.runAsync(
          () => M03Fixture.open(
            role: DeviceRole.client,
            syncMode: SyncMode.localOnly,
          ),
        ))!;
        addTearDown(fixture.close);
        await tester.runAsync(() async {
          await DirectSyncSettings(
            apiBaseUrl: 'https://r17-pairing.invalid',
            peerDeviceId: '',
            setupComplete: false,
            autoSyncEnabled: false,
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
        final settingsBefore = DirectSyncSettings.load().toJson();
        final durableBefore = (await tester.runAsync(
          () => _readDurableState(fixture),
        ))!;

        await tester.pumpWidget(
          m03App(
            SyncSetupPage(
              store: fixture.store,
              onDone: () async {
                doneCalls += 1;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(
          tester.element(find.byType(SyncSetupPage)),
        );
        final codeField = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('direct_pairing_code'),
        );
        final button = find.widgetWithText(
          FilledButton,
          tr.text('connect_to_store'),
        );
        await tester.ensureVisible(codeField);
        await tester.enterText(codeField, pairingCode);
        tester.testTextInput.hide();
        await tester.pump();
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.runAsync(
          () => iceStarted.future.timeout(const Duration(seconds: 5)),
        );

        expect(claims, hasLength(1));
        expect(iceCalls, 1);
        expect(fixture.store.runtime.identity.deviceToken,
            'r17-provisional-token');
        expect(DirectSyncSettings.load().peerDeviceId, before.hostDeviceId);
        expect(tester.widget<FilledButton>(button).onPressed, isNull);
        await tester.tap(button);
        await tester.pump();
        expect(claims, hasLength(1));
        expect(iceCalls, 1);
        expect(doneCalls, 0);

        releaseIceFailure.complete(
          http.Response(
            '{"ok":false,"error":"controlled snapshot transport failure"}',
            500,
            headers: {'content-type': 'application/json'},
          ),
        );
        await _waitFor(
          tester,
          () =>
              SyncDiagnosticsLog.lines.value.any(
                (line) => line.contains(
                  'snapshot remains pending; retry will reuse provisional claim',
                ),
              ) &&
              tester.widget<FilledButton>(button).onPressed != null,
        );
        expect(claims, hasLength(1));
        expect(registrations, hasLength(1));
        expect(doneCalls, 0);
        expect(fixture.store.runtime.identity.isClient, isTrue);
        expect(fixture.store.runtime.identity.deviceToken,
            'r17-provisional-token');
        expect(fixture.store.runtime.identity.hostDeviceId,
            'r17-w3-aux069-host-device');
        expect(DirectSyncSettings.load().peerDeviceId,
            'r17-w3-aux069-host-device');
        expect(DirectSyncSettings.load().setupComplete, isFalse);
        final pendingScope = jsonDecode(
          LocalDatabaseService.getString('direct_pairing_pending_bootstrap_v1')!,
        ) as Map<String, dynamic>;
        expect(pendingScope['apiBaseUrl'], 'https://r17-pairing.invalid');
        expect(pendingScope['storeId'], before.storeId);
        expect(pendingScope['branchId'], before.branchId);
        expect(pendingScope['peerDeviceId'], 'r17-w3-aux069-host-device');
        expect(pendingScope['deviceId'], before.deviceId);
        expect(pendingScope['hostDeviceId'], 'r17-w3-aux069-host-device');
        final durableAfterFailure =
            await tester.runAsync(() => _readDurableState(fixture));
        expect(durableAfterFailure?['app_identity_v1'],
            isNot(durableBefore['app_identity_v1']));
        expect(durableAfterFailure?[DirectSyncSettings.storageKey],
            isNot(durableBefore[DirectSyncSettings.storageKey]));
        for (final key in <String>[
          'host_authoritative_sync_device_state_v1',
          'sales',
          'sale_items',
          'products',
          'journal_entries',
          'journal_lines',
          'sync_events',
          'pending_sync_changes',
          'sync_queue',
        ]) {
          expect(durableAfterFailure?[key], durableBefore[key], reason: key);
        }
        expect(settingsBefore['setupComplete'], isFalse);
      }, () => MockClient(respond));
    },
  );
}
