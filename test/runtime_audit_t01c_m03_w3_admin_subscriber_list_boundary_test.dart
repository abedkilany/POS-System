import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, List<Map<String, Object?>>>> _localRows(
  M03Fixture fixture,
) async {
  final result = <String, List<Map<String, Object?>>{};
  for (final table in <String>['settings', 'local_key_values']) {
    final rows = await fixture.database
        .customSelect('SELECT key, value FROM $table ORDER BY key')
        .get();
    result[table] = rows
        .map((row) => <String, Object?>{
              'key': row.read<String>('key'),
              'value': row.read<String>('value'),
            })
        .toList(growable: false);
  }
  return result;
}

void main() {
  test('M03 admin subscriber list fetch decodes the selected endpoint response',
      () async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(request.method, 'GET');
      expect(request.url.path, '/api/admin/subscribers');
      expect(request.headers['accept'], 'application/json');
      expect(request.headers['authorization'], 'Bearer m03-admin-list-token');
      return http.Response(
        jsonEncode(<String, Object?>{
          'ok': true,
          'summary': <String, Object?>{'total': 1, 'active': 1},
          'subscribers': <Object?>[
            <String, Object?>{
              'account_id': 'm03-subscriber-list-account',
              'store_id': 'm03-subscriber-list-store',
              'subscription_id': 'm03-subscriber-list-subscription',
              'username': 'm03-list-user',
              'full_name': 'M03 List User',
              'store_slug': 'm03-list-store',
              'store_name': 'M03 List Store',
              'plan': 'standard',
              'subscription_status': 'active',
              'account_status': 'active',
              'devices_limit': 4,
              'device_count': 2,
              'direct_sync_enabled': true,
            },
          ],
        }),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    });
    final service = AccountAuthService(client: client);

    final result = await service.fetchAdminSubscribers(
      adminToken: ' m03-admin-list-token ',
    );

    expect(result.ok, isTrue);
    expect(result.summary, <String, dynamic>{'total': 1, 'active': 1});
    expect(result.subscribers, hasLength(1));
    expect(result.subscribers.single.accountId, 'm03-subscriber-list-account');
    expect(result.subscribers.single.storeName, 'M03 List Store');
    expect(result.subscribers.single.deviceCount, 2);
    expect(requests, 1);
    client.close();
  });

  test('M03 admin subscriber list rejects a blank token before HTTP',
      () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{"ok":true}', 200);
    });
    final service = AccountAuthService(client: client);

    final result = await service.fetchAdminSubscribers(adminToken: ' \t ');

    expect(result.ok, isFalse);
    expect(result.message, 'Please sign in again as admin@ventio.');
    expect(result.subscribers, isEmpty);
    expect(requests, 0);
    client.close();
  });

  test('M03 overlapping admin subscriber list reads retain both responses',
      () async {
    final bothRequestsReceived = Completer<void>();
    var requests = 0;
    final client = MockClient((request) async {
      final ordinal = ++requests;
      expect(request.method, 'GET');
      expect(request.url.path, '/api/admin/subscribers');
      expect(request.headers['authorization'], 'Bearer m03-admin-list-token');
      if (requests == 2) bothRequestsReceived.complete();
      await bothRequestsReceived.future;
      return http.Response(
        jsonEncode(<String, Object?>{
          'ok': true,
          'summary': <String, Object?>{'requestOrdinal': ordinal},
          'subscribers': <Object?>[],
        }),
        200,
      );
    });
    final service = AccountAuthService(client: client);

    final results = await Future.wait<AdminSubscribersResult>([
      service.fetchAdminSubscribers(adminToken: 'm03-admin-list-token'),
      service.fetchAdminSubscribers(adminToken: 'm03-admin-list-token'),
    ]);

    expect(requests, 2);
    expect(results, everyElement(predicate<AdminSubscribersResult>((result) => result.ok)));
    expect(
      results.map((result) => result.summary['requestOrdinal']).toSet(),
      <int>{1, 2},
    );
    client.close();
  });

  testWidgets(
    'M03 subscriber list HTTP read leaves local SQLite settings unchanged',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final before = await _localRows(fixture);
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.method, 'GET');
        expect(request.url.path, '/api/admin/subscribers');
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'summary': <String, Object?>{'total': 1},
            'subscribers': <Object?>[
              <String, Object?>{
                'account_id': 'm03-read-only-account',
                'store_id': 'm03-read-only-store',
                'subscription_id': 'm03-read-only-subscription',
                'username': 'm03-read-only-user',
                'full_name': 'M03 Read Only User',
                'store_slug': 'm03-read-only-store',
                'store_name': 'M03 Read Only Store',
                'plan': 'standard',
                'subscription_status': 'active',
                'account_status': 'active',
                'devices_limit': 2,
                'device_count': 1,
                'direct_sync_enabled': false,
              },
            ],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = AccountAuthService(client: client);
      addTearDown(client.close);

      final result = await service.fetchAdminSubscribers(
        adminToken: 'm03-read-only-token',
      );

      expect(requests, 1);
      expect(result.ok, isTrue);
      expect(result.subscribers.single.accountId, 'm03-read-only-account');
      expect(await _localRows(fixture), before);
    },
  );

  testWidgets(
    'M03 replaying subscriber list GET preserves the same local read result',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final before = await _localRows(fixture);
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.method, 'GET');
        expect(request.url.path, '/api/admin/subscribers');
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'summary': <String, Object?>{'total': 1, 'active': 1},
            'subscribers': <Object?>[
              <String, Object?>{
                'account_id': 'm03-replay-read-account',
                'store_id': 'm03-replay-read-store',
                'subscription_id': 'm03-replay-read-subscription',
                'username': 'm03-replay-read-user',
                'full_name': 'M03 Replay Read User',
                'store_slug': 'm03-replay-read-store',
                'store_name': 'M03 Replay Read Store',
                'plan': 'standard',
                'subscription_status': 'active',
                'account_status': 'active',
                'devices_limit': 2,
                'device_count': 1,
                'direct_sync_enabled': false,
              },
            ],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = AccountAuthService(client: client);
      addTearDown(client.close);

      final first = await service.fetchAdminSubscribers(
        adminToken: 'm03-replay-read-token',
      );
      final replay = await service.fetchAdminSubscribers(
        adminToken: 'm03-replay-read-token',
      );

      expect(requests, 2);
      expect(first.ok, isTrue);
      expect(replay.ok, isTrue);
      expect(replay.summary, first.summary);
      expect(replay.subscribers.single.accountId,
          first.subscribers.single.accountId);
      expect(await _localRows(fixture), before);
    },
  );

  testWidgets(
    'M03 failed subscriber list GET leaves local SQLite unchanged',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final before = await _localRows(fixture);
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.method, 'GET');
        expect(request.url.path, '/api/admin/subscribers');
        return http.Response(
          '{"ok":false,"error":"M03 injected admin list failure"}',
          503,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = AccountAuthService(client: client);
      addTearDown(client.close);

      final result = await service.fetchAdminSubscribers(
        adminToken: 'm03-failed-list-token',
      );

      expect(requests, 1);
      expect(result.ok, isFalse);
      expect(result.message, 'M03 injected admin list failure');
      expect(result.subscribers, isEmpty);
      expect(await _localRows(fixture), before);
    },
  );
}
