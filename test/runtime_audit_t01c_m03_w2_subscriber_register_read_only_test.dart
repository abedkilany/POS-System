import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('AUX-028 register hydration performs only its subscriber read',
      (tester) async {
    m03UseWideView(tester);
    await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-register-read-only',
      storeId: '',
      branchId: '',
      subscriptionStatus: 'active',
      adminToken: 'm03-register-read-only-token',
    ));
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(
        jsonEncode(<String, Object?>{
          'ok': true,
          'summary': <String, Object?>{
            'accounts': 1,
            'stores': 1,
            'trial_subscriptions': 0,
            'active_subscriptions': 1,
            'expired_trials': 0,
          },
          'subscribers': <Map<String, Object?>>[
            <String, Object?>{
              'account_id': 'm03-register-read-account',
              'store_id': 'ST-M03-REGISTER-READ',
              'subscription_id': 'm03-register-read-subscription',
              'username': 'reader',
              'full_name': 'M03 Read Owner',
              'store_slug': 'm03-register-read',
              'store_name': 'M03 Register Read Store',
              'plan': 'standard',
              'subscription_status': 'active',
              'account_status': 'active',
              'devices_limit': 1,
              'device_count': 1,
              'direct_sync_enabled': false,
            },
          ],
        }),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
    }, () => client);

    expect(requests, hasLength(1));
    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/api/admin/subscribers');
    expect(requests.single.headers['Authorization'],
        'Bearer m03-register-read-only-token');
    expect(requests.single.body, isEmpty);
    expect(find.text('reader@m03-register-read'), findsOneWidget);
    expect(find.text('M03 Register Read Store'), findsOneWidget);
  });
}
