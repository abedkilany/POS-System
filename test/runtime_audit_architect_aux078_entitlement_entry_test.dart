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
    'AUD-T01C-ARCH-AUX078 active session refresh retains cache and reuses pending intent on failure',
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

        Future<void> enterSync({required bool? allowed}) async {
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
                  line.contains('allowed=${allowed ?? 'unknown'}')) &&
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
        final firstRequest =
            jsonDecode(requests.single.body) as Map<String, dynamic>;
        expect(firstRequest['refreshToken'], 'm03-old-refresh');
        expect(firstRequest['requestId'], isNotEmpty);
        expect(firstRequest['accountId'], 'm03-entitlement-account');
        expect(firstRequest['storeId'], 'ST-M03AUDIT');
        expect(firstRequest['branchId'], 'BR-M03AUDIT');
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

        void assertOnlySessionRequest() {
          expect(requests.map((r) => r.url.path).toList(),
              ['/api/auth/session']);
          expect(requests.first.method, 'POST');
          final body = jsonDecode(requests.first.body) as Map<String, dynamic>;
          expect(body['refreshToken'], 'm03-fresh-refresh');
          expect(body['requestId'], isNotEmpty);
          expect(body['accountId'], 'm03-entitlement-account');
          expect(body['storeId'], 'ST-M03AUDIT');
          expect(body['branchId'], 'BR-M03AUDIT');
        }

        // A transport failure never falls back to the retired Direct endpoint.
        phase = 'fallback';
        await enterSync(allowed: null);
        assertOnlySessionRequest();
        final afterFailureRaw =
            (await tester.runAsync(() => _rawCache(fixture)))!;
        final successCache = jsonDecode(successRaw) as Map<String, dynamic>;
        final failureCache = jsonDecode(afterFailureRaw) as Map<String, dynamic>;
        final successBusinessCache = Map<String, dynamic>.of(successCache)
          ..remove('pendingRefreshRequestId');
        final failureBusinessCache = Map<String, dynamic>.of(failureCache)
          ..remove('pendingRefreshRequestId');
        expect(failureBusinessCache, successBusinessCache);
        final pendingRequestId = failureCache['pendingRefreshRequestId'];
        expect(pendingRequestId, isNotEmpty);
        expect(secure['account_auth_account_token_v1'], 'm03-fresh-account');

        // A denied retry retains the last valid cache and the same intent ID.
        phase = 'denied';
        await enterSync(allowed: null);
        assertOnlySessionRequest();
        final deniedBody =
            jsonDecode(requests.single.body) as Map<String, dynamic>;
        expect(deniedBody['requestId'], pendingRequestId);
        final afterDenied =
            jsonDecode((await tester.runAsync(() => _rawCache(fixture)))!)
                as Map<String, dynamic>;
        expect(afterDenied['pendingRefreshRequestId'], pendingRequestId);
        final deniedBusinessCache = Map<String, dynamic>.of(afterDenied)
          ..remove('pendingRefreshRequestId');
        expect(deniedBusinessCache, successBusinessCache);
        expect(secure['account_auth_refresh_token_v1'], 'm03-fresh-refresh');
        expect(secure['account_auth_admin_token_v1'], 'm03-admin-retained');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }, () => MockClient(respond));
    },
  );
}
