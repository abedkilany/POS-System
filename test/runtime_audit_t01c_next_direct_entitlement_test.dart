import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

const _adminTokenKey = 'account_auth_admin_token_v1';
const _accountTokenKey = 'account_auth_account_token_v1';
const _refreshTokenKey = 'account_auth_refresh_token_v1';

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('T01C Direct entitlement session did not settle');
}

Future<void> _enterSettings(WidgetTester tester, M03Fixture fixture) async {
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
}

Future<Map<String, Object?>> _cacheRow(M03Fixture fixture) async {
  await LocalDatabaseService.flushPendingWrites();
  final row = await fixture.database.customSelect(
    'SELECT key, value FROM local_key_values WHERE key = ?',
    variables: const <Variable<Object>>[
      Variable<String>(AccountAuthCache.key),
    ],
  ).getSingle();
  return row.data;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUD-T01C-NEXT-A04-AUX-078-ID-01 lost refresh response replays one rotation after reopen',
    (tester) async {
      m03UseWideView(tester);
      final databaseFile = File(
        '${Directory.systemTemp.path}/t01c-entitlement-${DateTime.now().microsecondsSinceEpoch}.sqlite',
      );
      final secure = <String, String>{};
      final requests = <http.Request>[];
      final receiptByRequestId = <String, Map<String, Object?>>{};
      final requestFingerprintById = <String, String>{};
      var loseFirstResponse = true;
      var serverRotations = 0;
      var expectedRefreshToken = 'initial-refresh-token';
      late M03Fixture fixture;

      http.Response responseForRotation(int rotation) {
        final accountToken = 'account-token-$rotation';
        final refreshToken = 'refresh-token-$rotation';
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'accountId': 't01c-entitlement-account',
            'storeId': 'ST-M03AUDIT',
            'branchId': 'BR-M03AUDIT',
            'username': 'owner',
            'subscriptionStatus': 'active',
            'directSyncEnabled': true,
            'adminToken': 'admin-token-$rotation',
            'accountToken': accountToken,
            'refreshToken': refreshToken,
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }

      Future<http.Response> respond(http.Request request) async {
        requests.add(request);
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/session');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final requestId = body['requestId'] as String;
        final refreshToken = body['refreshToken'] as String;
        expect(requestId, isNotEmpty);
        expect(body['accountId'], 't01c-entitlement-account');
        expect(body['storeId'], 'ST-M03AUDIT');
        expect(body['branchId'], 'BR-M03AUDIT');
        final existing = receiptByRequestId[requestId];
        if (existing != null) {
          expect(requestFingerprintById[requestId], refreshToken);
          return http.Response(
            jsonEncode(existing),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        expect(refreshToken, expectedRefreshToken);
        serverRotations++;
        final response = responseForRotation(serverRotations);
        final result = jsonDecode(response.body) as Map<String, Object?>;
        receiptByRequestId[requestId] = result;
        requestFingerprintById[requestId] = refreshToken;
        expectedRefreshToken = result['refreshToken']! as String;
        if (loseFirstResponse) {
          loseFirstResponse = false;
          throw http.ClientException(
            'controlled response loss after refresh receipt commit',
          );
        }
        return response;
      }

      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secure,
        ),
      ))!;
      addTearDown(() async {
        await fixture.close();
        if (databaseFile.existsSync()) await databaseFile.delete();
      });

      await http.runWithClient(() async {
        await tester.runAsync(() async {
          await const VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'https://entitlement.invalid',
          ).save();
          await AccountAuthCache.save(
            const AccountAuthCache(
              mode: 'login',
              accountId: 't01c-entitlement-account',
              storeId: 'ST-M03AUDIT',
              branchId: 'BR-M03AUDIT',
              subscriptionStatus: 'active',
              adminToken: 'initial-admin-token',
              accountToken: 'initial-account-token',
              refreshToken: 'initial-refresh-token',
              directSyncEnabled: false,
            ),
          );
        });

        SyncDiagnosticsLog.clear();
        await _enterSettings(tester, fixture);
        await _waitFor(
          tester,
          () => SyncDiagnosticsLog.lines.value.any(
            (line) => line.contains('directPlanAccess:sessionFailed'),
          ),
        );
        expect(requests, hasLength(1));
        final lostRequest = jsonDecode(requests.single.body) as Map<String, dynamic>;
        final requestId = lostRequest['requestId'] as String;
        expect(lostRequest['refreshToken'], 'initial-refresh-token');
        expect(serverRotations, 1);
        expect(await AccountAuthCache.loadPendingRefreshRequestId(), requestId);
        expect(AccountAuthCache.load()?.refreshToken, 'initial-refresh-token');
        final pendingRow = await _cacheRow(fixture);
        final pendingJson = jsonDecode(pendingRow['value']! as String)
            as Map<String, dynamic>;
        final pendingMeta = jsonDecode(
          LocalDatabaseService.getString('account_auth_refresh_pending_v1')!,
        ) as Map<String, dynamic>;
        expect(pendingMeta['requestId'], requestId);
        expect(
          LocalDatabaseService.getString('account_auth_refresh_pending_v1'),
          isNot(contains('initial-refresh-token')),
        );
        expect(pendingJson.containsKey('pendingRefreshRequestId'), isFalse);
        expect(pendingJson.containsKey('refreshToken'), isFalse);
        expect(secure[_refreshTokenKey], 'initial-refresh-token');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(fixture.close);

        fixture = (await tester.runAsync(
          () => M03Fixture.open(
            file: databaseFile,
            secureStorageValues: secure,
          ),
        ))!;
        SyncDiagnosticsLog.clear();
        await _enterSettings(tester, fixture);
        await _waitFor(
          tester,
          () => SyncDiagnosticsLog.lines.value.any(
            (line) =>
                line.contains('directPlanAccess:final') &&
                line.contains('allowed=true'),
          ),
        );
        expect(requests, hasLength(2));
        final replayRequest = jsonDecode(requests.last.body) as Map<String, dynamic>;
        expect(replayRequest['requestId'], requestId);
        expect(replayRequest['refreshToken'], 'initial-refresh-token');
        expect(serverRotations, 1);
        expect(await AccountAuthCache.loadPendingRefreshRequestId(), isEmpty);
        expect(AccountAuthCache.load()?.accountToken, 'account-token-1');
        expect(AccountAuthCache.load()?.refreshToken, 'refresh-token-1');
        expect(secure[_adminTokenKey], 'admin-token-1');
        expect(secure[_accountTokenKey], 'account-token-1');
        expect(secure[_refreshTokenKey], 'refresh-token-1');
        final replayedRow = await _cacheRow(fixture);
        final replayedJson = jsonDecode(replayedRow['value']! as String)
            as Map<String, dynamic>;
        expect(replayedJson['directSyncEnabled'], isTrue);
        expect(replayedJson.containsKey('pendingRefreshRequestId'), isFalse);
        expect(replayedJson.containsKey('refreshToken'), isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        SyncDiagnosticsLog.clear();
        await _enterSettings(tester, fixture);
        await _waitFor(
          tester,
          () => SyncDiagnosticsLog.lines.value.any(
            (line) =>
                line.contains('directPlanAccess:final') &&
                line.contains('allowed=true'),
          ),
        );
        expect(requests, hasLength(3));
        final distinctRequest =
            jsonDecode(requests.last.body) as Map<String, dynamic>;
        expect(distinctRequest['requestId'], isNot(requestId));
        expect(distinctRequest['refreshToken'], 'refresh-token-1');
        expect(serverRotations, 2);
        expect(await AccountAuthCache.loadPendingRefreshRequestId(), isEmpty);
        expect(AccountAuthCache.load()?.accountToken, 'account-token-2');
        expect(AccountAuthCache.load()?.refreshToken, 'refresh-token-2');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }, () => MockClient(respond));
    },
  );

  testWidgets(
    'AUD-T01C-NEXT-AUX-078 overlapping Settings refreshes ignore stale rotated response',
    (tester) async {
      m03UseWideView(tester);
      final databaseFile = File(
        '${Directory.systemTemp.path}/t01c-entitlement-overlap-${DateTime.now().microsecondsSinceEpoch}.sqlite',
      );
      final secure = <String, String>{};
      final requests = <http.Request>[];
      final firstRequestEntered = Completer<void>();
      final releaseOldResponse = Completer<http.Response>();
      var serverRotations = 0;
      late M03Fixture fixture;

      http.Response responseForRotation(int rotation) => http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'accountId': 't01c-entitlement-overlap-account',
              'storeId': 'ST-M03AUDIT',
              'branchId': 'BR-M03AUDIT',
              'username': 'owner',
              'subscriptionStatus': 'active',
              'directSyncEnabled': true,
              'adminToken': 'overlap-admin-$rotation',
              'accountToken': 'overlap-account-$rotation',
              'refreshToken': 'overlap-refresh-$rotation',
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );

      Future<http.Response> respond(http.Request request) async {
        requests.add(request);
        expect(request.url.path, '/api/auth/session');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final refreshToken = body['refreshToken'] as String;
        expect(body['requestId'], isNotEmpty);
        if (refreshToken == 'overlap-refresh-0') {
          serverRotations++;
          if (!firstRequestEntered.isCompleted) {
            firstRequestEntered.complete();
          }
          return releaseOldResponse.future;
        }
        if (refreshToken == 'overlap-refresh-1') {
          serverRotations++;
          return responseForRotation(2);
        }
        throw StateError('Unexpected refresh token in overlapping refresh.');
      }

      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secure,
        ),
      ))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await fixture.close();
        if (databaseFile.existsSync()) await databaseFile.delete();
      });

      await http.runWithClient(() async {
        await tester.runAsync(() async {
          await const VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'https://entitlement-overlap.invalid',
          ).save();
          await AccountAuthCache.saveStrict(
            const AccountAuthCache(
              mode: 'login',
              accountId: 't01c-entitlement-overlap-account',
              storeId: 'ST-M03AUDIT',
              branchId: 'BR-M03AUDIT',
              subscriptionStatus: 'active',
              adminToken: 'overlap-admin-0',
              accountToken: 'overlap-account-0',
              refreshToken: 'overlap-refresh-0',
              directSyncEnabled: false,
            ),
          );
        });

        SyncDiagnosticsLog.clear();
        await _enterSettings(tester, fixture);
        await _waitFor(tester, () => firstRequestEntered.isCompleted);
        final firstBody =
            jsonDecode(requests.single.body) as Map<String, dynamic>;
        final firstRequestId = firstBody['requestId'] as String;

        // A second mounted Settings entry for the same token shares the pending
        // refresh future and does not issue a duplicate server rotation.
        await tester.pumpWidget(const SizedBox.shrink());
        await _enterSettings(tester, fixture);
        expect(requests, hasLength(1));

        // Model a newer authorized rotation reaching the durable cache while
        // the older request response is still in flight. The third Settings
        // entry submits the new token; its response returns before the old one.
        await tester.runAsync(() async {
          await AccountAuthCache.saveStrict(
            const AccountAuthCache(
              mode: 'login',
              accountId: 't01c-entitlement-overlap-account',
              storeId: 'ST-M03AUDIT',
              branchId: 'BR-M03AUDIT',
              subscriptionStatus: 'active',
              adminToken: 'overlap-admin-1',
              accountToken: 'overlap-account-1',
              refreshToken: 'overlap-refresh-1',
              directSyncEnabled: false,
            ),
          );
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await _enterSettings(tester, fixture);
        await _waitFor(
          tester,
          () => SyncDiagnosticsLog.lines.value.any(
            (line) =>
                line.contains('directPlanAccess:final') &&
                line.contains('allowed=true'),
          ),
        );
        expect(requests, hasLength(2));
        final newestBody =
            jsonDecode(requests.last.body) as Map<String, dynamic>;
        expect(newestBody['refreshToken'], 'overlap-refresh-1');
        expect(newestBody['requestId'], isNot(firstRequestId));
        expect(serverRotations, 2);
        expect(AccountAuthCache.load()?.accountToken, 'overlap-account-2');
        expect(AccountAuthCache.load()?.refreshToken, 'overlap-refresh-2');
        expect(secure[_adminTokenKey], 'overlap-admin-2');
        expect(secure[_accountTokenKey], 'overlap-account-2');
        expect(secure[_refreshTokenKey], 'overlap-refresh-2');

        releaseOldResponse.complete(responseForRotation(1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
        expect(AccountAuthCache.load()?.accountToken, 'overlap-account-2');
        expect(AccountAuthCache.load()?.refreshToken, 'overlap-refresh-2');
        expect(secure[_adminTokenKey], 'overlap-admin-2');
        expect(secure[_accountTokenKey], 'overlap-account-2');
        expect(secure[_refreshTokenKey], 'overlap-refresh-2');
        final durableRow = await _cacheRow(fixture);
        final durableJson = jsonDecode(durableRow['value']! as String)
            as Map<String, dynamic>;
        expect(durableJson['directSyncEnabled'], isTrue);
        expect(durableJson['accountId'], 't01c-entitlement-overlap-account');
        expect(durableJson['storeId'], 'ST-M03AUDIT');
        expect(durableJson['branchId'], 'BR-M03AUDIT');
        expect(durableJson.containsKey('accountToken'), isFalse);
        expect(durableJson.containsKey('refreshToken'), isFalse);
      }, () => MockClient(respond));
    },
  );
}
