import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, List<Map<String, Object?>>>> _localRows(
  M03Fixture fixture,
) async {
  final result = <String, List<Map<String, Object?>>>{};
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
  testWidgets(
    'M03 admin subscriber page shows a failed list read without local writes',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(
        const AccountAuthCache(
          mode: 'platform_admin',
          accountId: 'm03-page-list-admin',
          storeId: '',
          branchId: '',
          subscriptionStatus: '',
          adminToken: 'm03-page-list-token',
        ),
      );
      final before = await _localRows(fixture);

      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        expect(request.method, 'GET');
        expect(request.url.path, '/api/admin/subscribers');
        expect(request.headers['authorization'], 'Bearer m03-page-list-token');
        return http.Response(
          '{"ok":false,"error":"M03 injected admin list failure"}',
          503,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);

      await http.runWithClient(() async {
        await tester.pumpWidget(m03App(const AdminSubscribersPage()));
        await tester.pumpAndSettle();

        expect(requestCount, 1);
        expect(find.text('M03 injected admin list failure'), findsOneWidget);
        expect(await _localRows(fixture), before);
      }, () => client);
    },
  );
}
