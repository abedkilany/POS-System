import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 subscriber management resumes from the durable admin cache after reopen',
    (tester) async {
      final root = await Directory.systemTemp.createTemp(
        'm03-admin-subscriber-restart-',
      );
      addTearDown(() => root.delete(recursive: true));
      final databaseFile = File(
        '${root.path}${Platform.pathSeparator}admin.sqlite',
      );
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secureValues,
      );
      addTearDown(fixture.close);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'm03-restart-admin',
        storeId: 'ST-M03-RESTART-ADMIN',
        branchId: 'BR-M03-RESTART-ADMIN',
        subscriptionStatus: 'active',
        adminToken: 'm03-restart-admin-token',
      ));

      await fixture.close();
      fixture = await M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secureValues,
      );
      final cache = AccountAuthCache.load();
      final rawCacheRow = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[
          Variable<String>(AccountAuthCache.key),
        ],
      ).getSingle();
      final rawCache = jsonDecode(rawCacheRow.read<String>('value'))
          as Map<String, dynamic>;
      expect(cache?.adminToken, 'm03-restart-admin-token');
      expect(rawCache['accountId'], 'm03-restart-admin');

      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/subscribers') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'summary': <String, Object?>{'total': 1},
              'subscribers': <Object?>[
                <String, Object?>{
                  'account_id': 'm03-restart-subscriber',
                  'store_id': 'ST-M03-RESTART-SUBSCRIBER',
                  'subscription_id': 'm03-restart-plan',
                  'username': 'm03restartuser',
                  'full_name': 'M03 Restart Subscriber',
                  'store_slug': 'm03-restart-store',
                  'store_name': 'M03 Restart Store',
                  'plan': 'standard',
                  'subscription_status': 'active',
                  'account_status': 'active',
                  'devices_limit': 3,
                  'device_count': 1,
                  'direct_sync_enabled': false,
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{"ok":false,"error":"unexpected request"}', 404);
      });
      addTearDown(client.close);

      m03UseWideView(tester);
      await tester.runAsync(() async {
        await http.runWithClient(() async {
          await tester.pumpWidget(m03App(const AdminSubscribersPage()));
          await tester.pumpAndSettle();
          expect(
            find.text('m03restartuser@m03-restart-store'),
            findsOneWidget,
          );
        }, () => client);
      });

      expect(requests, hasLength(1));
      expect(requests.single.method, 'GET');
      expect(requests.single.headers['authorization'],
          'Bearer m03-restart-admin-token');
    },
  );
}
