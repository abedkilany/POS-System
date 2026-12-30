import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _accountTokenKey = 'account_auth_account_token_v1';
const _refreshTokenKey = 'account_auth_refresh_token_v1';
const _adminTokenKey = 'account_auth_admin_token_v1';
const _freshAccountToken = 'r17-a05-w3-fresh-account-token';
const _freshRefreshToken = 'r17-a05-w3-fresh-refresh-token';

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('R17-A05-W3-10 Settings entitlement overlap did not settle');
}

Future<void> _enterSync(
  WidgetTester tester,
  M03Fixture fixture,
  Key pageKey,
) async {
  await tester.pumpWidget(
    m03App(
      SettingsPage(
        key: pageKey,
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  final tr = AppLocalizations.of(tester.element(find.byKey(pageKey)));
  final syncNav = find
      .descendant(of: find.byKey(pageKey), matching: find.text(tr.text('sync')))
      .first;
  await tester.ensureVisible(syncNav);
  await tester.tap(syncNav);
  await tester.pump(const Duration(milliseconds: 350));
}

Future<Map<String, Object?>> _cacheRow(M03Fixture fixture) async {
  await LocalDatabaseService.flushPendingWrites();
  final row = await fixture.database
      .customSelect(
    'SELECT key, value FROM local_key_values WHERE key = ?',
    variables: const <Variable<Object>>[
      Variable<String>(AccountAuthCache.key),
    ],
      )
      .getSingle();
  return row.data;
}

Finder _directTile() => find.byWidgetPredicate(
  (widget) =>
    widget is ExpansionTile &&
    widget.title is Text &&
      (widget.title as Text).data == 'Direct',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A05-W3-10 AUX-078 overlapping Settings entries share one coherent cache',
    (tester) async {
      m03UseWideView(tester);
      final requests = <http.Request>[];
      final firstResponse = Completer<http.Response>();
      late M03Fixture fixture;

      Future<http.Response> respond(http.Request request) async {
        requests.add(request);
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/session');
        final call = requests.length;
        if (call == 1) return firstResponse.future;
        return http.Response(
          '{"ok":false,"error":"unexpected extra session refresh"}',
          500,
        );
      }

      Future<http.Response> success() async => http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'accountId': 'r17-a05-w3-account',
              'storeId': 'ST-M03AUDIT',
              'branchId': 'BR-M03AUDIT',
              'subscriptionStatus': 'active',
              'accountToken': _freshAccountToken,
              'refreshToken': _freshRefreshToken,
              'directSyncEnabled': true,
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );

      await http.runWithClient(() async {
        fixture = (await tester.runAsync(() => M03Fixture.open()))!;
        addTearDown(fixture.close);
        await tester.runAsync(() async {
          await const VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'https://entitlement.invalid',
          ).save();
          await AccountAuthCache.save(
            const AccountAuthCache(
            mode: 'login',
            accountId: 'r17-a05-w3-account',
            storeId: 'ST-M03AUDIT',
            branchId: 'BR-M03AUDIT',
            subscriptionStatus: 'active',
            adminToken: 'r17-a05-w3-admin-token',
            accountToken: 'r17-a05-w3-old-account-token',
            refreshToken: 'r17-a05-w3-old-refresh-token',
            directSyncEnabled: false,
            ),
          );
        });

        SyncDiagnosticsLog.clear();
        await _enterSync(
          tester,
          fixture,
          const ValueKey<String>('first-entry'),
        );
        await _waitFor(tester, () => requests.length == 1);
        expect(requests, hasLength(1));
        expect(jsonDecode(requests.single.body), <String, String>{
          'refreshToken': 'r17-a05-w3-old-refresh-token',
          'requestId':
              'account-refresh-${sha256.convert(utf8.encode('r17-a05-w3-old-refresh-token'))}',
        });

        // The first Settings entry remains in flight while a fresh entry
        // starts its own entitlement refresh against the same stored token.
        await _enterSync(
          tester,
          fixture,
          const ValueKey<String>('second-entry'),
        );
        await _waitFor(tester, () => requests.length == 1);
        expect(requests, hasLength(1));
        expect(
          requests.map((request) => jsonDecode(request.body)).toList(),
          equals(<Map<String, String>>[
            <String, String>{
              'refreshToken': 'r17-a05-w3-old-refresh-token',
              'requestId':
                  'account-refresh-${sha256.convert(utf8.encode('r17-a05-w3-old-refresh-token'))}',
            },
          ]),
        );

        // Both entries share the same in-flight refresh for the token. The
        // single controlled reply is published to the mounted entry only.
        firstResponse.complete(await success());
        await _waitFor(
          tester,
          () => SyncDiagnosticsLog.lines.value.any(
            (line) =>
                line.contains('directPlanAccess:final') &&
                line.contains('allowed=true'),
          ),
        );
        await _waitFor(
          tester,
          () =>
              LocalDatabaseService.getSecureString(_accountTokenKey) ==
                  _freshAccountToken &&
              LocalDatabaseService.getSecureString(_refreshTokenKey) ==
                  _freshRefreshToken,
        );
        await LocalDatabaseService.flushPendingWrites();

        expect(requests, hasLength(1));
        expect(
          fixture.store.security.hasPermission(AppPermission.syncManage),
          isTrue,
        );
        final directTile = _directTile();
        expect(directTile, findsOneWidget);
        final switchFinder = find.descendant(
          of: directTile,
          matching: find.byType(Switch),
        );
        expect(switchFinder, findsOneWidget);
        expect(tester.widget<Switch>(switchFinder).onChanged, isNotNull);
        expect(tester.widget<Switch>(switchFinder).value, isFalse);
        expect(fixture.store.runtime.identity.isDirectEnabled, isFalse);

        final cacheRows = await fixture.database
            .customSelect(
          'SELECT key, value FROM local_key_values WHERE key = ?',
          variables: const <Variable<Object>>[
            Variable<String>(AccountAuthCache.key),
          ],
            )
            .get();
        expect(cacheRows, hasLength(1));
        final decoded =
            jsonDecode(cacheRows.single.read<String>('value'))
            as Map<String, dynamic>;
        expect(decoded['directSyncEnabled'], isTrue);
        expect(decoded['storeId'], 'ST-M03AUDIT');
        expect(decoded['branchId'], 'BR-M03AUDIT');
        expect(decoded.containsKey('accountToken'), isFalse);
        expect(decoded.containsKey('refreshToken'), isFalse);
        expect(decoded.containsKey('adminToken'), isFalse);
        expect(AccountAuthCache.load()?.accountToken, _freshAccountToken);
        expect(AccountAuthCache.load()?.refreshToken, _freshRefreshToken);
        expect(
          LocalDatabaseService.getSecureString(_accountTokenKey),
          _freshAccountToken,
        );
        expect(
          LocalDatabaseService.getSecureString(_refreshTokenKey),
          _freshRefreshToken,
        );
        expect(
          LocalDatabaseService.getSecureString(_adminTokenKey),
          'r17-a05-w3-admin-token',
        );
        final durableCache = await _cacheRow(fixture);
        expect(durableCache['key'], AccountAuthCache.key);
        expect(
          jsonDecode(durableCache['value']! as String),
          containsPair('directSyncEnabled', true),
        );
      }, () => MockClient(respond));
    },
  );
}
