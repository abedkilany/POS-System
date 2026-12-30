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

import 'runtime_audit_t01c_m03_fixture.dart';

const _accountTokenKey = 'account_auth_account_token_v1';
const _refreshTokenKey = 'account_auth_refresh_token_v1';
const _adminTokenKey = 'account_auth_admin_token_v1';
const _stableAccountToken = 'r17-a05-w3-retry-account-token';
const _stableRefreshToken = 'r17-a05-w3-retry-refresh-token';

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('R17-A05-W3-12 Settings entitlement retry did not settle');
}

Future<void> _enterSync(WidgetTester tester, M03Fixture fixture) async {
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
  final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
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
          line.contains('ok=true') &&
          line.contains('allowed=true'),
    ) &&
        SyncDiagnosticsLog.lines.value.any(
          (line) =>
              line.contains('directPlanAccess:final') &&
              line.contains('allowed=true'),
        ),
  );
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A05-W3-12 AUX-078 sequential entitlement replay keeps one coherent cache',
    (tester) async {
      m03UseWideView(tester);
      final secure = <String, String>{};
      final requests = <http.Request>[];
      late M03Fixture fixture;

      Future<http.Response> respond(http.Request request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'accountId': 'r17-a05-w3-retry-account',
            'storeId': 'ST-M03AUDIT',
            'branchId': 'BR-M03AUDIT',
            'subscriptionStatus': 'active',
            'directSyncEnabled': true,
          }),
          200,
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
            accountId: 'r17-a05-w3-retry-account',
            storeId: 'ST-M03AUDIT',
            branchId: 'BR-M03AUDIT',
            subscriptionStatus: 'active',
            adminToken: 'r17-a05-w3-retry-admin',
            accountToken: _stableAccountToken,
            refreshToken: _stableRefreshToken,
            directSyncEnabled: false,
            ),
          );
        });

        SyncDiagnosticsLog.clear();
        await _enterSync(tester, fixture);
        expect(requests, hasLength(1));
        final afterFirst = await _cacheRow(fixture);
        final firstCache =
            jsonDecode(afterFirst['value']! as String) as Map<String, dynamic>;
        expect(firstCache['directSyncEnabled'], isTrue);
        expect(firstCache['storeId'], 'ST-M03AUDIT');
        expect(firstCache['branchId'], 'BR-M03AUDIT');
        expect(firstCache.containsKey('accountToken'), isFalse);
        expect(firstCache.containsKey('refreshToken'), isFalse);
        expect(firstCache.containsKey('adminToken'), isFalse);

        // Finish the first route and its cache write before starting a new
        // entry, so this is a sequential retry rather than an overlap.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        SyncDiagnosticsLog.clear();
        await _enterSync(tester, fixture);
        expect(requests, hasLength(2));
        expect(requests.map((request) => request.method).toList(), <String>[
          'POST',
          'POST',
        ]);
        expect(
          requests.map((request) => request.url.toString()).toList(),
          <String>[
            'https://entitlement.invalid/api/auth/session',
            'https://entitlement.invalid/api/auth/session',
          ],
        );
        expect(requests.map((request) => jsonDecode(request.body)).toList(), <
          Map<String, String>
        >[
          <String, String>{
            'refreshToken': _stableRefreshToken,
            'requestId':
                'account-refresh-${sha256.convert(utf8.encode(_stableRefreshToken))}',
          },
          <String, String>{
            'refreshToken': _stableRefreshToken,
            'requestId':
                'account-refresh-${sha256.convert(utf8.encode(_stableRefreshToken))}',
          },
        ]);

        // A separately intended refresh starts from a new prior-token digest
        // and therefore carries a different, stable request ID.
        await AccountAuthService().refreshSession(
          accountToken: _stableAccountToken,
          refreshToken: 'r17-a05-w3-retry-fresh-intent-token',
        );
        expect(requests, hasLength(3));
        final freshIntent =
            jsonDecode(requests.last.body) as Map<String, dynamic>;
        expect(
          freshIntent['requestId'],
          isNot(
            (jsonDecode(requests.first.body)
                as Map<String, dynamic>)['requestId'],
          ),
        );
        expect(
          freshIntent['requestId'],
          'account-refresh-${sha256.convert(utf8.encode('r17-a05-w3-retry-fresh-intent-token'))}',
        );

        final afterSecond = await _cacheRow(fixture);
        expect(afterSecond['key'], AccountAuthCache.key);
        final secondCache =
            jsonDecode(afterSecond['value']! as String) as Map<String, dynamic>;
        for (final key in <String>[
          'mode',
          'accountId',
          'storeId',
          'branchId',
          'subscriptionStatus',
          'directSyncEnabled',
        ]) {
          expect(secondCache[key], firstCache[key], reason: key);
        }
        expect(secondCache['directSyncEnabled'], isTrue);
        expect(secondCache.containsKey('accountToken'), isFalse);
        expect(secondCache.containsKey('refreshToken'), isFalse);
        expect(secondCache.containsKey('adminToken'), isFalse);
        expect(AccountAuthCache.load()?.accountToken, _stableAccountToken);
        expect(AccountAuthCache.load()?.refreshToken, _stableRefreshToken);
        expect(
          LocalDatabaseService.getSecureString(_accountTokenKey),
          _stableAccountToken,
        );
        expect(
          LocalDatabaseService.getSecureString(_refreshTokenKey),
          _stableRefreshToken,
        );
        expect(
          LocalDatabaseService.getSecureString(_adminTokenKey),
          'r17-a05-w3-retry-admin',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }, () => MockClient(respond));
    },
  );
}
