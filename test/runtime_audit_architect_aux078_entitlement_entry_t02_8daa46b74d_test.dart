// T02 targeted integration: 653933ee4eca898751d62f4f1a7e0b970c77872e
// Original witness: test/runtime_audit_architect_aux078_entitlement_entry_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

// The real controls use SQLite and may await native I/O. Advance both
// the widget clock and real I/O; do not settle an indeterminate spinner.
Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (condition()) return;
    await tester.runAsync(() => Future<void>.delayed(
        const Duration(milliseconds: 10)));
  }
  fail('Settings entitlement entry did not reach its expected state');
}

Future<String> _rawCache(M03Fixture fixture) async {
  await LocalDatabaseService.flushPendingWrites();
  final row = await fixture.database.customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
    variables: const <Variable<Object>>[
      Variable<String>(AccountAuthCache.key),
    ],
  ).getSingle();
  return row.read<String>('value');
}

Finder _directTile() => find.byWidgetPredicate((widget) =>
    widget is ExpansionTile &&
    widget.title is Text &&
    (widget.title as Text).data == 'Direct');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUD-T01C-ARCH-AUX078 Settings refresh and fallback preserve exact entitlement cache and secure tokens',
    (tester) async {
      m03UseWideView(tester);
      final secure = <String, String>{};
      final requests = <http.Request>[];
      var phase = 'primary';
      late M03Fixture fixture;

      Future<http.Response> respond(http.Request request) async {
        requests.add(request);
        if (request.url.path == '/api/auth/session') {
          if (phase == 'fallback') {
            throw http.ClientException('isolated session transport failure');
          }
          if (phase == 'denied') {
            return http.Response('{"ok":false,"error":"expired"}', 401);
          }
          return http.Response(jsonEncode(<String, Object?>{
            'ok': true,
            'accountId': 'm03-entitlement-account',
            'storeId': 'ST-M03AUDIT',
            'branchId': 'BR-M03AUDIT',
            'subscriptionStatus': 'active',
            'accountToken': 'm03-fresh-account',
            'refreshToken': 'm03-fresh-refresh',
            'directSyncEnabled': true,
          }), 200, headers: {'content-type': 'application/json'});
        }
        if (request.url.path == '/api/sync/entitlement') {
          return http.Response(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': 'ST-M03AUDIT',
            'branchId': 'BR-M03AUDIT',
            'directSyncEnabled': phase == 'fallback',
          }), 200, headers: {'content-type': 'application/json'});
        }
        // No external network or other endpoint is used by this witness.
        return http.Response('{"ok":false,"error":"unexpected endpoint"}', 500);
      }

      await http.runWithClient(() async {
        fixture = (await tester.runAsync(
          () => M03Fixture.open(secureStorageValues: secure),
        ))!;
        await tester.runAsync(() async {
          await const VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'https://entitlement.invalid',
          ).save();
          await AccountAuthCache.save(const AccountAuthCache(
            mode: 'login',
            accountId: 'm03-entitlement-account',
            storeId: 'ST-M03AUDIT',
            branchId: 'BR-M03AUDIT',
            subscriptionStatus: 'active',
            adminToken: 'm03-admin-retained',
            accountToken: 'm03-old-account',
            refreshToken: 'm03-old-refresh',
            directSyncEnabled: false,
          ));
        });

        final beforeRaw = (await tester.runAsync(() => _rawCache(fixture)))!;
        expect(jsonDecode(beforeRaw)['directSyncEnabled'], isFalse);
        expect(secure['account_auth_account_token_v1'], 'm03-old-account');
        expect(secure['account_auth_refresh_token_v1'], 'm03-old-refresh');

        Future<void> enterSync({required bool allowed}) async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          SyncDiagnosticsLog.clear();
          requests.clear();
          await tester.pumpWidget(m03App(Scaffold(
            body: SettingsPage(
              store: fixture.store,
              onLocaleChanged: (_) {},
              onThemeModeChanged: (_) {},
              themeMode: ThemeMode.light,
            ),
          )));
          await tester.pumpAndSettle();
          final tr = AppLocalizations.of(
              tester.element(find.byType(SettingsPage)));
          final nav = find.text(tr.text('sync')).first;
          await tester.ensureVisible(nav);
          await tester.tap(nav);
          await tester.pump(const Duration(milliseconds: 350));
          await _waitFor(tester, () =>
              SyncDiagnosticsLog.lines.value.any((line) =>
                  line.contains('directPlanAccess:final') &&
                  line.contains('allowed=$allowed')) &&
              _directTile().evaluate().length == 1);
          final tile = _directTile();
          final control = find.descendant(of: tile, matching: find.byType(Switch));
          expect(control, findsOneWidget);
          expect(tester.widget<Switch>(control).onChanged,
              allowed ? isNotNull : isNull);
          // Access verification never turns on Direct by itself.
          expect(tester.widget<Switch>(control).value, isFalse);
          expect(fixture.store.runtime.identity.isDirectEnabled, isFalse);
          if (!allowed) {
            expect(find.descendant(
              of: tile,
              matching: find.text(tr.text('direct_sync_plan_locked_short')),
            ), findsOneWidget);
          }
        }

        await enterSync(allowed: true);
        expect(requests.map((r) => r.url.path).toList(),
            ['/api/auth/session']);
        expect(requests.single.method, 'POST');
        expect(jsonDecode(requests.single.body),
            {'refreshToken': 'm03-old-refresh'});
        final successRaw = (await tester.runAsync(() => _rawCache(fixture)))!;
        final success = jsonDecode(successRaw) as Map<String, dynamic>;
        expect(success['directSyncEnabled'], isTrue);
        expect(success['storeId'], 'ST-M03AUDIT');
        expect(success['branchId'], 'BR-M03AUDIT');
        expect(success['subscriptionStatus'], 'active');
        expect(success.containsKey('accountToken'), isFalse);
        expect(success.containsKey('refreshToken'), isFalse);
        expect(success.containsKey('adminToken'), isFalse);
        expect(secure['account_auth_account_token_v1'], 'm03-fresh-account');
        expect(secure['account_auth_refresh_token_v1'], 'm03-fresh-refresh');
        expect(secure['account_auth_admin_token_v1'], 'm03-admin-retained');
        expect(AccountAuthCache.load()?.accountToken, 'm03-fresh-account');

        final device = fixture.store.runtime.identity;
        void assertFallbackRequest() {
          expect(requests.map((r) => r.url.path).toList(),
              ['/api/auth/session', '/api/sync/entitlement']);
          expect(requests.first.method, 'POST');
          expect(jsonDecode(requests.first.body),
              {'refreshToken': 'm03-fresh-refresh'});
          final fallback = requests.last;
          expect(fallback.method, 'GET');
          expect(fallback.url.host, 'entitlement.invalid');
          expect(fallback.url.queryParameters,
              {'store_id': device.storeId, 'branch_id': device.branchId});
          expect(fallback.headers['x-device-id'], device.deviceId);
          expect(fallback.headers['x-device-token'], device.deviceToken);
        }

        // A transport exception used to skip the entitlement fallback.
        phase = 'fallback';
        await enterSync(allowed: true);
        assertFallbackRequest();
        expect(await tester.runAsync(() => _rawCache(fixture)), successRaw);
        expect(secure['account_auth_account_token_v1'], 'm03-fresh-account');

        // A denied live fallback must override previously cached entitlement.
        phase = 'denied';
        await enterSync(allowed: false);
        assertFallbackRequest();
        expect(await tester.runAsync(() => _rawCache(fixture)), successRaw);
        expect(secure['account_auth_refresh_token_v1'], 'm03-fresh-refresh');
        expect(secure['account_auth_admin_token_v1'], 'm03-admin-retained');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }, () => MockClient(respond));
    },
  );
}
