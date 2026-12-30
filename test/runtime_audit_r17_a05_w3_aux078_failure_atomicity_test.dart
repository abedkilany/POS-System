import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _accountTokenKey = 'account_auth_account_token_v1';
const _refreshTokenKey = 'account_auth_refresh_token_v1';
const _adminTokenKey = 'account_auth_admin_token_v1';

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('R17-A05-W3-11 Settings entitlement failure did not settle');
}

Future<String> _rawCache(M03Fixture fixture) async {
  await LocalDatabaseService.flushPendingWrites();
  final row = await fixture.database
      .customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
    variables: const <Variable<Object>>[
      Variable<String>(AccountAuthCache.key),
    ],
      )
      .getSingle();
  return row.read<String>('value');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A05-W3-11 AUX-078 503 session refresh preserves local cache preimage',
    (tester) async {
      m03UseWideView(tester);
      final secure = <String, String>{};
      final requests = <http.Request>[];
      late M03Fixture fixture;

      Future<http.Response> respond(http.Request request) async {
        requests.add(request);
        if (requests.length == 2) {
          return http.Response(jsonEncode(<String, Object?>{
            'ok': true,
            'accountId': 'r17-a05-w3-failure-account',
            'storeId': 'ST-M03AUDIT',
            'branchId': 'BR-M03AUDIT',
            'subscriptionStatus': 'active',
            'directSyncEnabled': true,
          }), 200, headers: const <String, String>{'content-type': 'application/json'});
        }
        return http.Response(
          '{"ok":false,"error":"controlled session unavailable"}',
          503,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }

      await http.runWithClient(() async {
        fixture = (await tester.runAsync(
          () => M03Fixture.open(secureStorageValues: secure),
        ))!;
        addTearDown(fixture.close);
        await tester.runAsync(() async {
          await const VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'https://entitlement.invalid',
          ).save();
          await AccountAuthCache.save(
            const AccountAuthCache(
            mode: 'login',
            accountId: 'r17-a05-w3-failure-account',
            storeId: 'ST-M03AUDIT',
            branchId: 'BR-M03AUDIT',
            subscriptionStatus: 'active',
            adminToken: 'r17-a05-w3-failure-admin',
            accountToken: 'r17-a05-w3-failure-account-token',
            refreshToken: 'r17-a05-w3-failure-refresh-token',
            directSyncEnabled: true,
            ),
          );
        });

        final beforeRaw = await tester.runAsync(() => _rawCache(fixture));
        final beforeJson = jsonDecode(beforeRaw!) as Map<String, dynamic>;
        final beforeSecure = Map<String, String>.of(secure);
        expect(beforeJson, <String, Object?>{
          'mode': 'login',
          'accountId': 'r17-a05-w3-failure-account',
          'storeId': 'ST-M03AUDIT',
          'branchId': 'BR-M03AUDIT',
          'subscriptionStatus': 'active',
          'username': '',
          'storeSlug': '',
          'storeName': '',
          'loginName': '',
          'accountType': '',
          'trialEndsAt': '',
          'devicesLimit': null,
          'lastVerifiedAt': '',
          'directSyncEnabled': true,
          'pendingRefreshRequestId': '',
        });
        expect(beforeSecure, <String, String>{
          _accountTokenKey: 'r17-a05-w3-failure-account-token',
          _refreshTokenKey: 'r17-a05-w3-failure-refresh-token',
          _adminTokenKey: 'r17-a05-w3-failure-admin',
        });

        SyncDiagnosticsLog.clear();
        await tester.pumpWidget(
          m03App(
            Scaffold(
          body: SettingsPage(
            store: fixture.store,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
          ),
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
        await tester.pump(const Duration(milliseconds: 350));

        await _waitFor(
          tester,
          () =>
              SyncDiagnosticsLog.lines.value.any(
            (line) =>
                line.contains('directPlanAccess:session ') &&
                    line.contains('ok=false'),
          ) &&
              SyncDiagnosticsLog.lines.value.any(
                (line) =>
                    line.contains('directPlanAccess:final') &&
                    line.contains('allowed=unknown'),
              ),
        );

        expect(requests, hasLength(1));
        expect(requests.single.method, 'POST');
        expect(
          requests.single.url.toString(),
          'https://entitlement.invalid/api/auth/session',
        );
        final failedRequest =
            jsonDecode(requests.single.body) as Map<String, dynamic>;
        expect(failedRequest['refreshToken'],
            'r17-a05-w3-failure-refresh-token');
        expect(failedRequest['requestId'], isNotEmpty);
        expect(failedRequest['accountId'], 'r17-a05-w3-failure-account');
        expect(failedRequest['storeId'], 'ST-M03AUDIT');
        expect(failedRequest['branchId'], 'BR-M03AUDIT');

        await LocalDatabaseService.flushPendingWrites();
        final failedRaw = await _rawCache(fixture);
        final failedJson = jsonDecode(failedRaw) as Map<String, dynamic>;
        final pendingRequestId = failedJson['pendingRefreshRequestId'];
        expect(pendingRequestId, isNotEmpty);
        final beforeBusinessCache = Map<String, dynamic>.of(beforeJson)
          ..remove('pendingRefreshRequestId');
        final failedBusinessCache = Map<String, dynamic>.of(failedJson)
          ..remove('pendingRefreshRequestId');
        expect(failedBusinessCache, beforeBusinessCache);
        expect(secure, beforeSecure);
        final loaded = AccountAuthCache.load();
        expect(loaded?.accountToken, 'r17-a05-w3-failure-account-token');
        expect(loaded?.refreshToken, 'r17-a05-w3-failure-refresh-token');
        expect(loaded?.adminToken, 'r17-a05-w3-failure-admin');
        expect(loaded?.directSyncEnabled, isTrue);
        expect(
          find.text(
            'Could not verify Direct Sync access. Recheck when online.',
          ),
          findsOneWidget,
        );
        final directTile = find.byWidgetPredicate((widget) =>
            widget is ExpansionTile && widget.title is Text &&
            (widget.title as Text).data == 'Direct');
        expect(directTile, findsOneWidget);
        final switchFinder = find.descendant(of: directTile, matching: find.byType(Switch));
        expect(switchFinder, findsOneWidget);
        expect(tester.widget<Switch>(switchFinder).onChanged, isNull);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        SyncDiagnosticsLog.clear();
        // Re-enter the actual Settings route to request a fresh decision.
        await tester.pumpWidget(m03App(Scaffold(body: SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        ))));
        await tester.pump(const Duration(milliseconds: 100));
        final recheckNav = find.text(tr.text('sync')).first;
        await tester.ensureVisible(recheckNav);
        await tester.tap(recheckNav);
        await tester.pump(const Duration(milliseconds: 350));
        await _waitFor(tester, () => SyncDiagnosticsLog.lines.value.any(
          (line) => line.contains('directPlanAccess:final') && line.contains('allowed=true'),
        ));
        expect(requests, hasLength(2));
        expect(
          (jsonDecode(requests.last.body) as Map<String, dynamic>)['requestId'],
          pendingRequestId,
        );
        expect(requests.every((request) => request.url.path == '/api/auth/session'), isTrue);
        expect(tester.widget<Switch>(switchFinder).onChanged, isNotNull);
        expect(AccountAuthCache.load()?.directSyncEnabled, isTrue);
        expect(LocalDatabaseService.getSecureString(_refreshTokenKey),
            'r17-a05-w3-failure-refresh-token');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }, () => MockClient(respond));
    },
  );
}
