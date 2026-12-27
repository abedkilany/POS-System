import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 refreshed Direct entitlement cache survives SQLite reopen',
    (tester) async {
      final root =
          Directory.systemTemp.createTempSync('m03-entitlement-reopen-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}/store.sqlite');
      final secureValues = <String, String>{};
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      await AccountAuthCache.save(
        const AccountAuthCache(
          mode: 'login',
          accountId: 'm03-entitlement-restart-account',
          storeId: 'ST-M03AUDIT',
          branchId: 'BR-M03AUDIT',
          subscriptionStatus: 'active',
          accountToken: 'm03-account-before-restart',
          refreshToken: 'm03-refresh-before-restart',
          directSyncEnabled: false,
        ),
      );
      final client = MockClient((request) async {
        expect(request.url.path, '/api/auth/session');
        return http.Response(
          '{"ok":true,"accountId":"m03-entitlement-restart-account",'
          '"storeId":"ST-M03AUDIT","branchId":"BR-M03AUDIT",'
          '"subscriptionStatus":"active",'
          '"accountToken":"m03-account-after-restart",'
          '"refreshToken":"m03-refresh-after-restart",'
          '"directSyncEnabled":true}',
          200,
        );
      });
      final service = AccountAuthService(client: client);
      final refreshed = await service.refreshSession(
        accountToken: 'm03-account-before-restart',
        refreshToken: 'm03-refresh-before-restart',
      );
      await AccountAuthService.cacheOnlineResult(refreshed, mode: 'login');
      client.close();
      await fixture.close();

      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      final reopened = AccountAuthCache.load();
      final persistedRow = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(AccountAuthCache.key),
        ],
      ).getSingle();
      final persisted =
          jsonDecode(persistedRow.read<String>('value')) as Map<String, dynamic>;

      expect(refreshed.ok, isTrue);
      expect(reopened?.accountToken, 'm03-account-after-restart');
      expect(reopened?.refreshToken, 'm03-refresh-after-restart');
      expect(reopened?.directSyncEnabled, isTrue);
      expect(persisted['directSyncEnabled'], isTrue);
      expect(persisted.containsKey('accountToken'), isFalse);
    },
  );

  testWidgets(
    'M03 overlapping Direct entitlement refreshes persist one coherent cache',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(
        const AccountAuthCache(
          mode: 'login',
          accountId: 'm03-entitlement-concurrent-account',
          storeId: 'ST-M03AUDIT',
          branchId: 'BR-M03AUDIT',
          subscriptionStatus: 'active',
          accountToken: 'm03-account-before-concurrent',
          refreshToken: 'm03-refresh-concurrent',
          directSyncEnabled: false,
        ),
      );
      final bothRequests = Completer<void>();
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/session');
        if (requestCount == 2) bothRequests.complete();
        await bothRequests.future;
        return http.Response(
          '{"ok":true,"accountId":"m03-entitlement-concurrent-account",'
          '"storeId":"ST-M03AUDIT","branchId":"BR-M03AUDIT",'
          '"subscriptionStatus":"active",'
          '"accountToken":"m03-account-after-concurrent",'
          '"refreshToken":"m03-refresh-after-concurrent",'
          '"directSyncEnabled":true}',
          200,
        );
      });
      final service = AccountAuthService(client: client);

      final results = await Future.wait<AccountAuthResult>([
        service.refreshSession(
          accountToken: 'm03-account-before-concurrent',
          refreshToken: 'm03-refresh-concurrent',
        ),
        service.refreshSession(
          accountToken: 'm03-account-before-concurrent',
          refreshToken: 'm03-refresh-concurrent',
        ),
      ]);
      await Future.wait<AccountAuthCache>([
        AccountAuthService.cacheOnlineResult(results[0], mode: 'login'),
        AccountAuthService.cacheOnlineResult(results[1], mode: 'login'),
      ]);

      expect(requestCount, 2);
      expect(results, everyElement(predicate<AccountAuthResult>((r) => r.ok)));
      final cacheRows = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(AccountAuthCache.key),
        ],
      ).get();
      expect(cacheRows, hasLength(1));
      final persisted =
          jsonDecode(cacheRows.single.read<String>('value'))
              as Map<String, dynamic>;
      expect(persisted['directSyncEnabled'], isTrue);
      expect(
        AccountAuthCache.load()?.accountToken,
        'm03-account-after-concurrent',
      );
      client.close();
    },
  );

  testWidgets(
    'M03 replayed Direct entitlement refresh reuses the same refresh token',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(
        const AccountAuthCache(
          mode: 'login',
          accountId: 'm03-entitlement-replay-account',
          storeId: 'ST-M03AUDIT',
          branchId: 'BR-M03AUDIT',
          subscriptionStatus: 'active',
          accountToken: 'm03-account-before-replay',
          refreshToken: 'm03-refresh-replay-token',
          directSyncEnabled: false,
        ),
      );
      final requestBodies = <String>[];
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/session');
        requestBodies.add(request.body);
        return http.Response(
          '{"ok":true,"accountId":"m03-entitlement-replay-account",'
          '"storeId":"ST-M03AUDIT","branchId":"BR-M03AUDIT",'
          '"subscriptionStatus":"active",'
          '"accountToken":"m03-account-after-replay",'
          '"refreshToken":"m03-refresh-after-replay",'
          '"directSyncEnabled":true}',
          200,
        );
      });
      final service = AccountAuthService(client: client);

      final first = await service.refreshSession(
        accountToken: 'm03-account-before-replay',
        refreshToken: 'm03-refresh-replay-token',
      );
      final replay = await service.refreshSession(
        accountToken: 'm03-account-before-replay',
        refreshToken: 'm03-refresh-replay-token',
      );
      await AccountAuthService.cacheOnlineResult(first, mode: 'login');
      await AccountAuthService.cacheOnlineResult(replay, mode: 'login');

      expect(first.ok, isTrue);
      expect(replay.ok, isTrue);
      expect(requestBodies, hasLength(2));
      expect(requestBodies[0], requestBodies[1]);
      expect(
        jsonDecode(requestBodies.single),
        <String, Object?>{'refreshToken': 'm03-refresh-replay-token'},
      );
      expect(
        AccountAuthCache.load()?.accountToken,
        'm03-account-after-replay',
      );
      expect(AccountAuthCache.load()?.directSyncEnabled, isTrue);
      client.close();
    },
  );

  testWidgets(
    'M03 failed Direct entitlement refresh preserves cached session state',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(
        const AccountAuthCache(
          mode: 'login',
          accountId: 'm03-entitlement-failure-account',
          storeId: 'ST-M03AUDIT',
          branchId: 'BR-M03AUDIT',
          subscriptionStatus: 'active',
          adminToken: 'm03-admin-stable',
          accountToken: 'm03-account-stable',
          refreshToken: 'm03-refresh-stable',
          directSyncEnabled: true,
        ),
      );
      final cacheBefore = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(AccountAuthCache.key),
        ],
      ).getSingle();
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.url.path, '/api/auth/session');
        return http.Response(
          '{"ok":false,"error":"M03 entitlement refresh unavailable"}',
          503,
        );
      });
      final service = AccountAuthService(client: client);

      final refreshed = await service.refreshSession(
        accountToken: 'm03-account-stable',
        refreshToken: 'm03-refresh-stable',
      );
      if (refreshed.ok) {
        await AccountAuthService.cacheOnlineResult(refreshed, mode: 'login');
      }

      final cacheAfter = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(AccountAuthCache.key),
        ],
      ).getSingle();
      expect(requests, 1);
      expect(refreshed.ok, isFalse);
      expect(
        cacheAfter.read<String>('value'),
        cacheBefore.read<String>('value'),
      );
      expect(AccountAuthCache.load()?.accountToken, 'm03-account-stable');
      expect(AccountAuthCache.load()?.directSyncEnabled, isTrue);
      client.close();
    },
  );

  testWidgets(
    'M03 successful Direct entitlement refresh persists account cache result',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(
        const AccountAuthCache(
          mode: 'login',
          accountId: 'm03-entitlement-account',
          storeId: 'ST-M03AUDIT',
          branchId: 'BR-M03AUDIT',
          subscriptionStatus: 'active',
          adminToken: 'm03-admin-before-refresh',
          accountToken: 'm03-account-before-refresh',
          refreshToken: 'm03-refresh-before-refresh',
          directSyncEnabled: false,
        ),
      );
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/session');
        expect(
          jsonDecode(request.body),
          <String, Object?>{'refreshToken': 'm03-refresh-before-refresh'},
        );
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'accountId': 'm03-entitlement-account',
            'storeId': 'ST-M03AUDIT',
            'branchId': 'BR-M03AUDIT',
            'subscriptionStatus': 'active',
            'accountToken': 'm03-account-after-refresh',
            'refreshToken': 'm03-refresh-after-refresh',
            'directSyncEnabled': true,
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = AccountAuthService(client: client);

      final refreshed = await service.refreshSession(
        accountToken: 'm03-account-before-refresh',
        refreshToken: 'm03-refresh-before-refresh',
      );
      final cache = await AccountAuthService.cacheOnlineResult(
        refreshed,
        mode: 'login',
      );

      expect(requests, 1);
      expect(refreshed.ok, isTrue);
      expect(cache.directSyncEnabled, isTrue);
      expect(cache.accountToken, 'm03-account-after-refresh');
      expect(cache.refreshToken, 'm03-refresh-after-refresh');
      expect(cache.adminToken, 'm03-admin-before-refresh');
      final cacheRow = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(AccountAuthCache.key),
        ],
      ).getSingle();
      final persisted =
          jsonDecode(cacheRow.read<String>('value')) as Map<String, dynamic>;
      expect(persisted['directSyncEnabled'], isTrue);
      expect(persisted.containsKey('accountToken'), isFalse);
      expect(
        AccountAuthCache.load()?.accountToken,
        'm03-account-after-refresh',
      );
      expect(
        DirectControlPlaneService(fixture.store).directSyncAllowedByPlatform,
        isTrue,
      );
      client.close();
    },
  );
}
